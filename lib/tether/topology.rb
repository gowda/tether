# frozen_string_literal: true

require_relative "topology/relations"
require_relative "topology/describe"
require_relative "topology/short_names"

module Tether
  # The resources of one repository and environment as a flow: where traffic
  # and events enter, what they reach, and what each part needs to run. Data
  # sources take part too, as resources another repository owns, such as a
  # shared load balancer.
  class Topology
    Node = Struct.new(:key, :type, :mode, :attributes, :rows, :placeholder, :children, :parents,
                      :routes, :owner, :folded, keyword_init: true) do
      def managed?
        mode == "managed"
      end

      def address
        rows.first&.fetch("address")
      end
    end

    Edge = Struct.new(:node, :label)
    Section = Struct.new(:title, :note, :roots, keyword_init: true)

    SECTIONS = [
      ["Ingress", "Where requests enter: the load balancer, the rules that route them, and the services behind them.",
       %w[aws_lb aws_lb_listener aws_route53_record]],
      ["Services without a load balancer", "ECS services that take no requests, such as workers.",
       %w[aws_ecs_service]],
      ["Events and messaging", "What sends events to this application and where they land.",
       %w[aws_cloudwatch_event_rule aws_sesv2_configuration_set aws_sns_topic aws_sqs_queue]],
      ["Monitoring", "Alarms that no resource above leads to.",
       %w[aws_cloudwatch_metric_alarm aws_route53_health_check aws_cloudwatch_log_group]]
    ].freeze

    ALIASES = { "aws_alb" => "aws_lb", "aws_alb_listener" => "aws_lb_listener",
                "aws_alb_target_group" => "aws_lb_target_group",
                "aws_alb_listener_rule" => "aws_lb_listener_rule" }.freeze

    include Describe
    include ShortNames

    # rows: state rows of one repository and environment, data sources
    # included, each with parsed attributes. owners: maps an ARN or an id to
    # the repository that manages it, for resources from other repositories.
    # tasks: running ECS tasks from discovery, each with its details.
    def initialize(rows, owners: {}, tasks: [])
      @owners = owners
      @tasks = tasks
      @repository = rows.first&.fetch("repository", nil)
      @environment = rows.first&.fetch("environment", nil)
      @nodes = {}
      # Managed rows first, so a data source that reads one of them joins it.
      rows.partition { |row| row.fetch("mode", "managed") == "managed" }.flatten(1).each { |row| add(row) }
      @nodes.each_value { |node| node.owner = owner_of(node) unless node.managed? }
      link
    end

    def nodes
      @nodes.values
    end

    def tasks_loaded?
      @tasks.any?
    end

    # The running tasks an ECS service started, from the last discovery.
    def tasks(node)
      return [] unless node.type == "aws_ecs_service"

      cluster = node.attributes["cluster"].to_s.split("/").last
      @tasks.select do |task|
        details = task["details"] || {}
        details["group"] == "service:#{node.attributes['name']}" &&
          details["cluster_arn"].to_s.split("/").last == cluster
      end
    end

    # Sections in order, each with its root nodes. Data sources that lead
    # nowhere, such as the caller identity, are left out.
    def sections
      placed = []
      list = SECTIONS.map do |title, note, types|
        roots = roots_of(types)
        placed.concat(roots)
        Section.new(title: title, note: note, roots: roots)
      end
      rest = roots_of(nil) - placed
      list << Section.new(title: "Other", note: "Resources that nothing above leads to.", roots: rest)
      list.reject { |section| section.roots.empty? }
    end

    # What the inline policies of this repository allow on a resource, by
    # exact ARN: "role ecs-task-shop may sns:Publish". Wildcards say too little.
    def grants(node)
      arn = node.attributes["arn"]
      arn && !node.type.end_with?("_policy", "_target") ? grant_index.fetch(arn, []) : []
    end

    # The statements of an inline policy, one line each.
    def statements(node)
      return [] unless node.type == "aws_iam_role_policy"

      policy_statements(node).map do |actions, resources|
        "#{actions.join(', ')} on #{resources.map { |r| short_resource(r) }.join(', ')}"
      end
    end

    def resource_count(node, seen = {})
      return 0 if seen[node.key]

      seen[node.key] = true
      own = node.managed? ? node.rows.size + node.routes.size : 0
      own + node.children.sum { |edge| resource_count(edge.node, seen) }
    end

    private

    def short_resource(arn)
      part = arn.split(":", 6).last.to_s
      part.empty? || part == "*" ? arn : part
    end

    def grant_index
      policies = nodes.select { |node| node.type == "aws_iam_role_policy" }
      @grant_index ||= policies.each_with_object({}) do |policy, index|
        policy_statements(policy).each do |actions, resources|
          resources.each { |arn| (index[arn] ||= []) << "role #{policy.attributes['role']} may #{actions.join(', ')}" }
        end
      end
    end

    def policy_statements(node)
      document = JSON.parse(node.attributes["policy"].to_s)
      Array(document["Statement"]).reject { |st| st["Effect"] == "Deny" }.map do |st|
        [Array(st["Action"]), Array(st["Resource"])]
      end
    rescue JSON::ParserError
      []
    end

    def roots_of(types)
      roots = nodes.select { |node| root?(node) && (types.nil? || types.include?(node.type)) }
      roots.sort_by { |node| [types ? types.index(node.type).to_i : 0, name(node).to_s] }
    end

    def root?(node)
      node.parents.empty? && !node.folded && (node.managed? || node.children.any?)
    end

    def add(row)
      attributes = row["attributes"] || {}
      type = ALIASES.fetch(row["type"], row["type"])
      managed = row.fetch("mode", "managed") == "managed"
      return add_managed(row, type, attributes) if managed

      key = "#{type}:#{attributes['arn'] || attributes['id']}"
      @nodes[key] ||= find_by_identity(type, attributes) || new_node(key, type, "data", attributes, [])
    end

    def add_managed(row, type, attributes)
      existing = @nodes[row["address"]]
      return existing.rows << row if existing

      @nodes[row["address"]] = new_node(row["address"], type, "managed", attributes, [row])
    end

    def new_node(key, type, mode, attributes, rows)
      Node.new(key: key, type: type, mode: mode, attributes: attributes, rows: rows, placeholder: false,
               children: [], parents: [], routes: [], folded: false)
    end

    # A data source that reads a resource this repository manages is the
    # same node.
    def find_by_identity(type, attributes)
      arn = attributes["arn"]
      arn && nodes.find { |node| node.type == type && node.attributes["arn"] == arn }
    end

    def link
      fold_forwarding_rules
      Relations::ALL.each { |relation| apply(relation) }
    end

    # A listener rule that forwards to a target group becomes a route on
    # that group, and the group hangs under the listener. Rules that
    # redirect or answer themselves stay under the listener.
    def fold_forwarding_rules
      nodes.select { |node| node.type == "aws_lb_listener_rule" }.each do |rule|
        groups = forward_targets(rule).filter_map { |arn| lookup("aws_lb_target_group", arn) }
        next if groups.empty?

        listener = lookup("aws_lb_listener", rule.attributes["listener_arn"])
        groups.each do |group|
          group.routes << rule
          connect(listener, group, "forwards to") if listener
        end
        rule.folded = true
      end
    end

    def forward_targets(rule)
      Array(rule.attributes["action"]).flat_map do |action|
        Relations.dig_all(action["forward"], "target_group", "arn") + [action["target_group_arn"]]
      end.compact.reject(&:empty?).uniq
    end

    def apply(relation)
      from_child = relation.from == :child
      own_type, other_type = from_child ? [relation.child, relation.parent] : [relation.parent, relation.child]
      nodes.select { |node| node.type == own_type && !node.folded }.each do |node|
        others(relation, node, other_type).each do |other|
          from_child ? connect(other, node, relation.label) : connect(node, other, relation.label)
        end
      end
    end

    def others(relation, node, other_type)
      references(relation, node).filter_map do |ref|
        lookup(other_type, ref) || (relation.placeholder && placeholder(other_type, ref)) || nil
      end
    end

    def references(relation, node)
      Array(relation.refs.call(node.attributes)).compact.map(&:to_s).reject(&:empty?).uniq
    end

    def connect(parent, child, label)
      return if parent.equal?(child) || parent.children.any? { |edge| edge.node.equal?(child) }

      parent.children << Edge.new(child, label)
      child.parents << Edge.new(parent, label)
    end

    def lookup(type, ref)
      wanted = normalize(ref)
      nodes.find { |node| node.type == type && !node.folded && identifiers(node).include?(wanted) }
    end

    def placeholder(type, ref)
      attributes = ref.start_with?("arn:") ? { "arn" => ref } : { "id" => ref }
      key = "#{type}:#{ref}"
      @nodes[key] ||= new_node(key, type, "external", attributes, []).tap do |node|
        node.placeholder = true
        node.owner = @owners[ref] || @owners[ref.split(%r{[:/]}).last]
      end
    end

    def identifiers(node)
      (@identifiers ||= {})[node.key] ||= compute_ids(node)
    end

    def compute_ids(node)
      a = node.attributes
      ids = %w[arn id name url dns_name repository_url fqdn configuration_set_name alarm_name].map { |k| a[k] }
      ids << "service/#{a['cluster'].to_s.split('/').last}/#{a['name']}" if node.type == "aws_ecs_service"
      Array(a["metric_transformation"]).each { |m| ids << "metric:#{m['namespace']}/#{m['name']}" }
      ids.compact.to_set { |id| normalize(id.to_s) }
    end

    def normalize(value)
      value.to_s.downcase.delete_suffix(".").delete_prefix("dualstack.")
    end

    def owner_of(node)
      arn = node.attributes["arn"]
      id = node.attributes["id"].to_s
      @owners[arn] || @owners[id]
    end
  end
end
