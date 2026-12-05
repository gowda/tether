# frozen_string_literal: true

class DiscoveryTopology
  TYPES = {
    "loadbalancer" => "aws_lb", "listener" => "aws_lb_listener", "targetgroup" => "aws_lb_target_group",
    "service" => "aws_ecs_service", "task-definition" => "aws_ecs_task_definition"
  }.freeze

  def initialize(inventory, items, tasks:, sampled_clusters:)
    selected_accounts = items.to_h { |item| [item.arn, item.account] }
    @inventory = inventory.group_by { |row| row["arn"] }.transform_values do |rows|
      rows.find { |row| row["account"] == selected_accounts[row["arn"]] } || rows.first
    end
    @items = items
    @tasks = tasks
    @sampled_clusters = sampled_clusters
    @rows = {}
    @links = Set.new
  end

  def build(excluded_services: Set.new, extra_services: [])
    @excluded_services = excluded_services
    arns = @items.map(&:arn)
    services = arns.select { |arn| type(arn) == "aws_ecs_service" }
    services.each { |arn| service(arn) }
    candidates = services | extra_services
    @inventory.each_key do |arn|
      balancer(arn, candidates, selected: arns.include?(arn)) if type(arn) == "aws_lb"
    end
    topology = Tether::Topology.new(@rows.values, tasks: @tasks, sampled_clusters: @sampled_clusters)
    connect(topology)
    topology
  end

  private

  def balancer(arn, services, selected:)
    details = facts(arn)
    links = balancer_links(details, services, selected)
    return unless selected || links.any?

    resource(arn)
    Array(details["listeners"]).each { |listener| link(arn, listener, "listener") }
    links.each do |group, members|
      link(arn, group, "target group")
      members.each do |member|
        service(member)
        link(group, member, "sends traffic to")
      end
    end
  end

  def balancer_links(details, services, selected)
    return recorded_links(details["target_group_services"], services, selected) if details.key?("target_group_services")

    groups = Array(details["target_groups"])
    observed = Array(details["services"])
    return target_services(groups, services, observed) unless selected

    observed.each { |member| service(member) }
    groups.index_with { [] }.merge(target_services(groups, services | observed, observed))
  end

  def recorded_links(memberships, services, selected)
    candidates = selected ? inventory_services : services
    links = memberships.to_h { |group, recorded| [group, recorded | candidate_members(group, candidates)] }
    return links_for_selected_services(links, services) unless selected

    links
  end

  def inventory_services
    @inventory.keys.select { |arn| type(arn) == "aws_ecs_service" }
  end

  def links_for_selected_services(links, services)
    links.transform_values { |members| members & services }.reject { |_, members| members.empty? }
  end

  def candidate_members(group, candidates)
    candidates.select { |arn| Array(facts(arn)["target_groups"]).include?(group) }
  end

  def target_services(groups, services, observed)
    groups.each_with_object({}) do |group, links|
      members = services.select do |arn|
        memberships = Array(facts(arn)["target_groups"])
        memberships.include?(group) || (memberships.empty? && groups.one? && observed.include?(arn))
      end
      links[group] = members unless members.empty?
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
    return if resource_type == "aws_ecs_service" && @excluded_services.include?(arn)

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
    @links.add([from, to, label]) if @rows.key?(from) && resource(to)
  end

  def connect(topology)
    nodes = topology.nodes.index_by(&:arn)
    nodes.each_value do |node|
      node.mode = "discovered"
      node.rows.clear
    end
    @links.each do |from, to, label|
      parent, child = nodes.values_at(from, to)
      parent.children << Tether::Topology::Edge.new(child, label)
      child.parents << Tether::Topology::Edge.new(parent, label)
    end
  end
end
