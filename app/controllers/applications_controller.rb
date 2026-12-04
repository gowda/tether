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
    @tab = TABS.key?(params[:tab]) ? params[:tab] : "flow"
    load_flow
    render :category if @topologies.empty?
  end

  private

  def load_flow
    repositories = @repositories.index_with(&:name).presence || { nil => @name }
    @topologies = repositories.transform_values { |name| project_context.topology(name, current_environment) }
                              .reject { |_, topology| topology.nodes.empty? }
    load_discovery_flow if @topologies.empty?
    @summary = ProjectSummary.new(project_context, environment: current_environment).application(@name)
  end

  def load_discovery_flow
    topology = DiscoveryTopology.new(
      project_context.store.inventory, @items,
      tasks: project_context.tasks,
      sampled_clusters: project_context.sampled_clusters
    ).build
    return if topology.nodes.empty?

    @topologies[nil] = topology
    @discovery_flow = true
  end
end
