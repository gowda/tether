# frozen_string_literal: true

# The landing page: each application with what it tracks, what needs
# attention, and the AWS services in use.
class OverviewController < ApplicationController
  def show
    @summary = ProjectSummary.new(project_context, environment: current_environment)
  end
end
