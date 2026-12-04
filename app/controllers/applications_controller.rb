# frozen_string_literal: true

# One application: a repository drawn as its request flow, or a category
# listed by service.
class ApplicationsController < ApplicationController
  TABS = { "flow" => "Request flow", "events" => "Events & messaging", "schedules" => "Scheduled jobs",
           "monitoring" => "Monitoring" }.freeze

  def show
    @name = project_context.application_named(params[:slug]) or raise ActiveRecord::RecordNotFound
    @items = project_context.items_in(@name)
    @repository = project_context.repository_for(@name)
    @tab = TABS.key?(params[:tab]) ? params[:tab] : "flow"
    load_flow
    render :category if @topology.nodes.empty?
  end

  private

  def load_flow
    @topology = project_context.topology(@repository&.name || @name, current_environment)
    @discovery_flow = @topology.nodes.empty?
    if @discovery_flow
      @topology = DiscoveryTopology.new(
        project_context.store.inventory, @items,
        tasks: project_context.tasks,
        discovered_accounts: project_context.discovered_accounts
      ).build
    end
    @flow = RequestFlow.new(@topology)
    @summary = ProjectSummary.new(project_context, environment: current_environment).application(@name)
  end
end
