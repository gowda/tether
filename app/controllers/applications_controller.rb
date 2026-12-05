# frozen_string_literal: true

# One application: a repository drawn as its request flow, or a category
# listed by service.
class ApplicationsController < ApplicationController
  TABS = { "flow" => "Request flow", "events" => "Events & messaging", "schedules" => "Scheduled jobs",
           "monitoring" => "Monitoring" }.freeze

  def show
    @name = project_context.application_named(params[:slug]) or raise ActiveRecord::RecordNotFound
    @items = project_context.items_in(@name).select { |item| in_environment?(item) }
    @repositories = project_context.repositories_for(@name)
    @linked_repository_ids = current_project.application_repositories.where(application: @name).pluck(:repository_id)
    @tabs = TABS
    @tab = @tabs.key?(params[:tab]) ? params[:tab] : "flow"
    load_flow
    render :category if @topologies.empty?
  end

  private

  def load_flow
    repositories = @repositories.index_with(&:name).presence || { nil => @name }
    @topologies = repositories.transform_values { |name| project_context.topology(name, current_environment) }
                              .reject { |_, topology| topology.nodes.empty? }
    load_discovery_flow
    summary = ProjectSummary.new(project_context, environment: current_environment)
    @summary = summary.application(@name, resources: @items)
  end

  def load_discovery_flow
    covered = state_flow_keys
    @discovery_items = @items.select { |item| item.discovered && covered.exclude?(item.key) }
    @hidden_workers = []
    return if @discovery_items.empty? && unrouted_state_services.empty?

    topology = discovery_topology
    return if topology.nodes.empty?

    discovered_paths = routed_service_arns([topology])
    @hidden_workers = unrouted_state_services.select { |node| discovered_paths.include?(service_arn(node)) }
    @routed_state_nodes = @hidden_workers.index_by { |node| service_arn(node) }
    @topologies[nil] = topology
  end

  def discovery_topology
    workers = unrouted_state_services.map { |node| service_arn(node) }
    DiscoveryTopology.new(
      project_context.store.inventory, @discovery_items,
      tasks: project_context.tasks, sampled_clusters: project_context.sampled_clusters
    ).build(excluded_services: excluded_discovery_services, extra_services: workers)
  end

  def excluded_discovery_services
    outside = project_context.items.reject { |item| in_environment?(item) }
    outside.to_set(&:arn) | state_routed_services
  end

  def routed_service_arns(topologies)
    topologies.flat_map do |topology|
      RequestFlow.new(topology).rows.filter_map { |row| service_arn(row.service) if row.service }
    end.to_set
  end

  def state_routed_services
    @state_routed_services ||= routed_service_arns(@topologies.values)
  end

  def unrouted_state_services
    @unrouted_state_services ||= @topologies.values.flat_map(&:nodes).select do |node|
      node.type == "aws_ecs_service" && state_routed_services.exclude?(service_arn(node))
    end
  end

  def service_arn(node)
    project_context.item_for_node(node)&.arn || node.arn
  end

  def in_environment?(item)
    item.state.empty? || item.state.any? { |row| row["environment"] == current_environment }
  end

  def state_flow_keys
    @topologies.values.flat_map(&:nodes).flat_map do |node|
      row_keys = node.rows.map { |row| Tether::Catalog::Item.state_key(row) }
      row_keys << node.attributes["arn"] if node.rows.empty?
      [project_context.item_for_node(node)&.key, *row_keys]
    end.to_set
  end
end
