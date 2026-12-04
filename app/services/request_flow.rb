# frozen_string_literal: true

# The request path of one repository and environment, as rows of hops:
# load balancer, listener, rule, target group, service and its running
# tasks. A hop repeats on each row it leads to; the view shows it once.
class RequestFlow
  Hop = Struct.new(:node, :supports, keyword_init: true)
  Row = Struct.new(:load_balancer, :listener, :rule, :target_group, :service, :tasks, keyword_init: true) do
    def default_rule?
      listener && target_group && rule.nil?
    end
  end

  # What hangs off each hop: the parts the view indents beneath it.
  SUPPORT_TYPES = %w[aws_security_group aws_route53_record aws_iam_role aws_cloudwatch_log_group
                     aws_cloudwatch_metric_alarm aws_appautoscaling_target aws_service_discovery_service
                     aws_ecr_repository].freeze

  attr_reader :topology

  def initialize(topology)
    @topology = topology
  end

  def rows
    @rows ||= load_balancers.flat_map { |balancer| balancer_rows(balancer) }
  end

  # ECS services that no target group sends requests to, such as workers.
  def workers
    topology.nodes.select do |node|
      node.type == "aws_ecs_service" && node.parents.none? { |edge| edge.node.type == "aws_lb_target_group" }
    end
  end

  def hop(node)
    node && Hop.new(node: node, supports: supports(node))
  end

  def supports(node)
    edges = node.children.select { |edge| SUPPORT_TYPES.include?(edge.node.type) }
    task_definition = node.children.find { |edge| edge.node.type == "aws_ecs_task_definition" }&.node
    edges += task_definition.children.select { |edge| SUPPORT_TYPES.include?(edge.node.type) } if task_definition
    edges.uniq { |edge| edge.node.key }
  end

  def task_definition(service)
    service.children.find { |edge| edge.node.type == "aws_ecs_task_definition" }&.node
  end

  delegate :tasks, to: :topology

  def desired(service)
    service.attributes["desired_count"]&.to_i
  end

  def short_of_desired?(service)
    topology.tasks_loaded?(service) && desired(service) && tasks(service).size < desired(service)
  end

  private

  def load_balancers
    balancers = topology.nodes.select do |node|
      node.type == "aws_lb" && (node.managed? || node.mode == "discovered" || listeners(node).any?)
    end
    balancers.sort_by { |node| topology.short_name(node).to_s }
  end

  def listeners(balancer)
    balancer.children.map(&:node).select { |node| node.type == "aws_lb_listener" }
            .sort_by { |node| -node.attributes["port"].to_i }
  end

  def balancer_rows(balancer)
    groups = balancer.children.map(&:node).select { |node| node.type == "aws_lb_target_group" }
    direct = groups.flat_map { |group| rule_rows(balancer, nil, nil, group) }
    rows = listener_rows(balancer) + direct
    rows.empty? ? [Row.new(load_balancer: balancer)] : rows
  end

  def listener_rows(balancer)
    listeners(balancer).flat_map do |listener|
      rules = rules_of(listener)
      next [Row.new(load_balancer: balancer, listener: listener)] if rules.empty?

      rules.flat_map { |rule, group| rule_rows(balancer, listener, rule, group) }
    end
  end

  def rule_rows(balancer, listener, rule, group)
    base = { load_balancer: balancer, listener: listener, rule: rule, target_group: group }
    services = group ? group.children.map(&:node).select { |node| node.type == "aws_ecs_service" } : []
    return [Row.new(**base)] if services.empty?

    services.map { |service| Row.new(**base, service: service, tasks: tasks(service)) }
  end

  # Each rule with the target group it forwards to, in priority order.
  def rules_of(listener)
    pairs = listener.children.flat_map { |edge| rule_pairs(edge.node, listener) }
    pairs.sort_by { |rule, _| rule.attributes["priority"].to_i } +
      topology.default_target_groups(listener).map { |group| [nil, group] }
  end

  def rule_pairs(node, listener)
    case node.type
    when "aws_lb_target_group"
      node.routes.filter_map { |rule| [rule, node] if rule.attributes["listener_arn"] == listener.arn }
    when "aws_lb_listener_rule"
      [[node, nil]]
    else []
    end
  end
end
