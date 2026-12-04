# frozen_string_literal: true

class DiscoveryTopology
  TYPES = {
    "loadbalancer" => "aws_lb", "listener" => "aws_lb_listener", "targetgroup" => "aws_lb_target_group",
    "service" => "aws_ecs_service", "task-definition" => "aws_ecs_task_definition"
  }.freeze

  def initialize(inventory, items, tasks:, discovered_accounts:)
    @inventory = inventory.index_by { |row| row["arn"] }
    @items = items
    @tasks = tasks
    @discovered_accounts = discovered_accounts
    @rows = {}
    @links = Set.new
  end

  def build
    @items.each do |item|
      case type(item.arn)
      when "aws_lb" then balancer(item.arn)
      when "aws_ecs_service" then service(item.arn)
      end
    end
    topology = Tether::Topology.new(@rows.values, tasks: @tasks, discovered_accounts: @discovered_accounts)
    connect(topology)
    topology
  end

  private

  def balancer(arn)
    resource(arn)
    details = facts(arn)
    Array(details["listeners"]).each { |listener| link(arn, listener, "listener") }
    groups = Array(details["target_groups"])
    services = Array(details["services"])
    groups.each do |group|
      link(arn, group, "target group")
      connect_services(group, services, groups.one?)
    end
    services.each { |service_arn| service(service_arn) }
  end

  def connect_services(group, services, only_group)
    services.each do |service_arn|
      memberships = Array(facts(service_arn)["target_groups"])
      link(group, service_arn, "sends traffic to") if memberships.include?(group) || (memberships.empty? && only_group)
    end
  end

  def service(arn)
    return unless resource(arn)

    definition = facts(arn)["task_definition_arn"]
    link(arn, definition, "runs") if definition
  end

  def facts(arn)
    @inventory.dig(arn, "details") || {}
  end

  def type(arn)
    return unless arn.to_s.match?(/\Aarn:[^:]+:(?:ecs|elasticloadbalancing):/)

    TYPES[arn.split(":", 6).last.split("/").first]
  end

  def resource(arn)
    resource_type = type(arn)
    return unless resource_type

    @rows[arn] ||= {
      "address" => arn, "type" => resource_type, "resource_id" => arn,
      "attributes" => attributes(arn)
    }
  end

  def attributes(arn)
    details = facts(arn)
    path = arn.split("/")
    name = path.length > 2 && %w[aws_lb aws_lb_target_group].include?(type(arn)) ? path[-2] : path.last
    details.slice("port", "protocol", "cluster").merge(
      "arn" => arn, "name" => name, "desired_count" => details["desired"],
      "running_count" => details["running"], "family" => name.split(":").first
    )
  end

  def link(from, to, label)
    @links.add([from, to, label]) if resource(to)
  end

  def connect(topology)
    nodes = topology.nodes.index_by(&:arn)
    nodes.each_value { |node| node.mode = "discovered" }
    @links.each do |from, to, label|
      parent, child = nodes.values_at(from, to)
      parent.children << Tether::Topology::Edge.new(child, label)
      child.parents << Tether::Topology::Edge.new(parent, label)
    end
  end
end
