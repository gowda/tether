# frozen_string_literal: true

# Matches the resource blocks of one repository and environment to the AWS
# resources they describe.
#
# - confirmed: a Terraform state names the resource
# - matched: the block's name or tags fit one resource, or one per
#   environment when the code serves every environment from one branch. An
#   ECS task definition counts as one resource with all its revisions.
# - ambiguous: they fit several in one environment, or the block makes
#   several (count, for_each)
#
# A block that fits nothing in AWS has no mapping.
class CodeMatcher
  NAME_ARGUMENTS = %w[name family bucket function_name identifier alarm_name].freeze
  REVISION = /:\d+\z/
  AWS_TYPES = Tether::TerraformImport::TYPES.invert.freeze

  Match = Struct.new(:block, :level, :arns, :candidates, keyword_init: true)

  def initialize(repository:, environment:, inventory:, state_rows:)
    @repository = repository
    @environment = environment.presence
    @inventory = inventory
    @state_rows = state_rows
  end

  def match(blocks)
    matches = blocks.filter_map { |block| match_block(block) }
    matched = matches.select { |m| m.level == "matched" }
    claimed = matched.flat_map(&:arns).tally
    matched.select { |m| m.arns.any? { |arn| claimed[arn] > 1 } }.each do |m|
      m.level = "ambiguous"
      m.arns = []
    end
    matches
  end

  private

  def match_block(block)
    aws_type = AWS_TYPES[block.type]
    return unless aws_type

    stated = state_arns(block)
    return Match.new(block: block, level: "confirmed", arns: stated, candidates: stated) if stated.any?

    fits = candidates(block, pool(aws_type))
    return if fits.empty?

    candidates = fits.pluck("arn")
    if !block.repeated && one_per_environment?(fits)
      Match.new(block: block, level: "matched", arns: candidates, candidates: candidates)
    else
      Match.new(block: block, level: "ambiguous", arns: [], candidates: candidates)
    end
  end

  # Whether the resources are one resource, or one in each environment.
  def one_per_environment?(resources)
    copies = resources.group_by do |r|
      r["resource_type"] == "ecs:task-definition" ? r["arn"].sub(REVISION, "") : r["arn"]
    end
    return true if copies.one?

    environments = copies.values.map { |list| list.first["tags"].to_h["environment"] }
    environments.none?(&:nil?) && environments.uniq.size == environments.size
  end

  def candidates(block, pool)
    values = [*NAME_ARGUMENTS.filter_map { |key| block.arguments[key] }, block.tags["Name"]].compact
    values.any? ? named(pool, values) : tagged(pool, block.tags.reject { |_, value| value.pattern })
  end

  # Resources one of whose names fits one of the values.
  def named(pool, values)
    pool.select { |r| names(r).any? { |name| values.any? { |v| v.match?(name) } } }
  end

  # Resources that carry every exact tag of the block.
  def tagged(pool, tags)
    return [] if tags.empty?

    pool.select { |r| tags.all? { |key, value| r["tags"].to_h[key] == value.text } }
  end

  # Resources of the type in this environment. A resource without an
  # environment tag may belong to any environment.
  def pool(aws_type)
    @inventory.select do |r|
      tagged = r["tags"].to_h["environment"]
      r["resource_type"] == aws_type && (@environment.nil? || tagged.nil? || tagged == @environment)
    end
  end

  # The names an ARN can go by: its Name tag and each part of its resource,
  # as targetgroup/shop-web/0a1b2c yields shop-web.
  def names(resource)
    [resource["tags"].to_h["Name"], *resource["arn"].split(":", 6).last.to_s.split(%r{[/:]})].compact
  end

  def state_arns(block)
    known = @inventory.to_set { |r| r["arn"] }
    rows = @state_rows.select do |row|
      row["repository"] == @repository && row["block_address"] == block.address &&
        (@environment.nil? || row["environment"] == @environment)
    end
    rows.filter_map { |row| row["arn"] if known.include?(row["arn"]) }.uniq
  end
end
