# frozen_string_literal: true

# One application: a repository drawn as its request flow, or a category
# listed by service.
class ApplicationsController < ApplicationController
  TABS = { "flow" => "Request flow", "events" => "Events & messaging", "schedules" => "Scheduled jobs",
           "monitoring" => "Monitoring" }.freeze

  def show
    @name = project_context.application_named(params[:slug]) or raise ActiveRecord::RecordNotFound
    @items = project_context.items_in(@name)
    @repositories = project_context.repositories_for(@name)
    @linked_repository_ids = current_project.application_repositories.where(application: @name).pluck(:repository_id)
    @tab = TABS.key?(params[:tab]) ? params[:tab] : "flow"
    load_flow
    render :category if @topologies.empty?
  end

  private

  def load_flow
    repositories = @repositories.index_with(&:name).presence || { nil => @name }
    @topologies = repositories.transform_values { |name| project_context.topology(name, current_environment) }
                              .reject { |_, topology| topology.nodes.empty? }
    load_discovery_flow
    @summary = ProjectSummary.new(project_context, environment: current_environment).application(@name)
  end

  def load_discovery_flow
    excluded = other_environment_arns
    covered = state_flow_keys | excluded
    @discovery_items = @items.select { |item| item.discovered && covered.exclude?(item.key) }
    return if @discovery_items.empty?

    topology = DiscoveryTopology.new(
      project_context.store.inventory, @discovery_items,
      tasks: project_context.tasks,
      sampled_clusters: project_context.sampled_clusters,
      excluded_arns: excluded
    ).build
    return if topology.nodes.empty?

    @topologies[nil] = topology
  end

  def other_environment_arns
    project_context.items.filter_map do |item|
      next unless item.discovered && item.state.any?

      item.arn if item.state.none? { |row| row["environment"] == current_environment }
    end.to_set
  end

  def state_flow_keys
    @topologies.values.flat_map(&:nodes).flat_map do |node|
      [node.attributes["arn"], *node.rows.map { |row| Tether::Catalog::Item.state_key(row) }]
    end.to_set
  end
end
