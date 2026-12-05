# frozen_string_literal: true

# The Terraform state of a repository, one source per environment. Optional:
# it confirms the blocks that the code alone could not pin to one resource.
class StateSourcesController < ApplicationController
  before_action :set_repository

  def index
    @source = new_source
  end

  # Adding a source for an environment replaces the earlier one.
  def create
    changes = StateSourceChanges.new(@repository, project_context)
    status = changes.replace(params.expect(state_source: %i[environment aws_account_id file bucket object_key]))
    @source = status == :ok ? new_source : changes.source
    respond_to do |format|
      format.turbo_stream { render :create, status: status }
      format.html { redirect_to repository_state_sources_path(@repository) }
    end
  end

  def destroy
    StateSourceChanges.new(@repository, project_context).remove(params.expect(:id))
    @source = new_source
    respond_to do |format|
      format.turbo_stream { render :destroy, status: :ok }
      format.html { redirect_to repository_state_sources_path(@repository) }
    end
  end

  private

  def set_repository
    @repository = current_project.repositories.find(params.expect(:repository_id))
  end

  def new_source
    @repository.state_sources.new(environment: current_environment,
                                  aws_account: current_project.aws_accounts.order(:name).first)
  end
end
