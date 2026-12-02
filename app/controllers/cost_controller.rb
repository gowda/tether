# frozen_string_literal: true

# What the AWS bill pays for, by business capability.
class CostController < ApplicationController
  def show
    @report = CostReport.new(current_project, project_context, month: params[:month])
    @capabilities = current_project.capabilities.order(:name)
  end

  def refresh
    current_project.aws_accounts.each { |account| CostJob.perform_later(account) }
    redirect_to cost_path
  end
end
