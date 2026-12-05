# frozen_string_literal: true

require_relative "relations/compute_rules"
require_relative "relations/traffic_rules"

module Tether
  # How discovered resources relate, from what AWS states about them:
  #
  # - owns: a part that exists for one resource and moves with it, as a
  #   task definition with its ECS service
  # - uses: a dependency shared by several resources, as a security group
  #   two services run in, or a database
  # - connects: traffic, as a load balancer to the service behind it
  #
  # A resource that only one other resource claims is owned by it; one that
  # several claim is used by each of them. See docs/design.md.
  class Relations
    Connection = Struct.new(:from, :to, :note, keyword_init: true)

    include ComputeRules
    include TrafficRules

    # Each resource type's rule, in the order they run.
    RULES = {
      "ecs:service" => :ecs_service, "lambda:function" => :lambda_function, "rds:db" => :database,
      "sqs:queue" => :queue, "ec2:security-group-rule" => :security_group_rule,
      "ec2:network-interface" => :network_interface, "cloudwatch:alarm" => :alarm,
      "cloudfront:distribution" => :distribution
    }.freeze

    # rows: inventory rows with arn, resource_type, region and details.
    def initialize(rows)
      @rows = rows
      @by_arn = rows.to_h { |r| [r["arn"], r] }
      @owner = {}
      @claims = Hash.new { |h, k| h[k] = [] }
      @connections = []
      build
    end

    attr_reader :connections

    def owner_of(arn)
      @owner[arn]
    end

    # The owners of a resource, nearest first.
    def owners(arn)
      chain = []
      while (arn = @owner[arn]) && !chain.include?(arn)
        chain << arn
      end
      chain
    end

    def root(arn)
      owners(arn).last || arn
    end

    def owned(arn)
      owned_index[arn] || []
    end

    # Everything a resource owns, and what those parts own.
    def parts(arn)
      seen = []
      queue = owned(arn).dup
      while (part = queue.shift)
        next if seen.include?(part) || part == arn

        seen << part
        queue.concat(owned(part))
      end
      seen
    end

    def uses(arn)
      uses_index[arn] || []
    end

    def used_by(arn)
      used_by_index[arn] || []
    end

    def traffic_in(arn)
      @connections.select { |c| c.to == arn }
    end

    def traffic_out(arn)
      @connections.select { |c| c.from == arn }
    end

    private

    def build
      RULES.each { |type, rule| of_type(type).each { |row| send(rule, row) } }
      @rows.each { |row| load_balancer_part(row) }
      settle_claims
      load_balancer_traffic
      database_users
    end

    # Claims with one claimant become ownership; the rest are uses.
    def settle_claims
      @uses = []
      @claims.each do |part, claimants|
        claimants = claimants.uniq - [part]
        if claimants.one? then own(claimants.first, part)
        else claimants.each { |claimant| @uses << [claimant, part] }
        end
      end
    end

    def own(owner, part)
      return unless owner && part && owner != part && @by_arn.key?(owner) && @by_arn.key?(part)

      @owner[part] ||= owner
    end

    def claim(claimant, part)
      @claims[part] << claimant if part && @by_arn.key?(part) && @by_arn.key?(claimant)
    end

    def claim_all(claimant, parts)
      parts.each { |part| claim(claimant, part) }
    end

    def connect(from, to, note)
      @connections << Connection.new(from: from, to: to, note: note) if @by_arn.key?(from) && @by_arn.key?(to)
    end

    def uses_index
      @uses_index ||= @uses.group_by(&:first).transform_values { |pairs| pairs.map(&:last).uniq }
    end

    def used_by_index
      @used_by_index ||= @uses.group_by(&:last).transform_values { |pairs| pairs.map(&:first).uniq }
    end

    def owned_index
      @owned_index ||= @owner.group_by(&:last).transform_values { |pairs| pairs.map(&:first) }
    end

    def of_type(type)
      @types ||= @rows.group_by { |r| r["resource_type"] }
      @types.fetch(type, [])
    end

    # arn:aws:ecs:us-east-1:111111111111:service/... -> us-east-1:111111111111
    def location(row)
      row["arn"].split(":")[3, 2].join(":")
    end

    def group_arns(row, ids)
      Array(ids).filter_map { |id| group_arn(row, id) }
    end

    def group_arn(row, id)
      return unless id.to_s.start_with?("sg-")

      security_groups[id] || "arn:aws:ec2:#{location(row)}:security-group/#{id}"
    end

    def security_groups
      @security_groups ||= of_type("ec2:security-group").to_h { |r| [r["arn"].split("/").last, r["arn"]] }
    end

    def log_groups(row, names)
      prefix = "arn:aws:logs:#{location(row)}:log-group:"
      names.compact.flat_map { |name| ["#{prefix}#{name}", "#{prefix}#{name}:*"] }
    end
  end
end
