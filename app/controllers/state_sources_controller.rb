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
    status = SourceLock.synchronize(current_project.id) { replace_source }
    respond_to do |format|
      format.turbo_stream { render :create, status: status }
      format.html { redirect_to repository_state_sources_path(@repository) }
    end
  end

  def destroy
    SourceLock.synchronize(current_project.id) do
      source = @repository.state_sources.find(params.expect(:id))
      project_context.store.replace_state(source.aws_account.slug, source.key, [])
      source.destroy!
      CodeHistoryJob.perform_later(@repository)
      @source = new_source
    end
    respond_to do |format|
      format.turbo_stream { render :destroy, status: :ok }
      format.html { redirect_to repository_state_sources_path(@repository) }
    end
  end

  private

  def replace_source
    @source = build_source(params.expect(state_source: %i[environment aws_account_id file bucket object_key]))
    previous = previous_state(@source)
    return :unprocessable_content unless save_source

    current = [@source.aws_account.slug, @source.key]
    project_context.store.replace_state(*previous, []) if previous.all? && previous != current
    StateSyncJob.perform_later(@repository)
    @source = new_source
    :ok
  end

  def save_source
    StateSource.transaction do
      @source.save!
      @source.file = nil
      StateUpload.new(@source).read! if @source.upload?
    end
    true
  rescue ActiveRecord::RecordInvalid
    false
  end

  def set_repository
    @repository = current_project.repositories.find(params.expect(:repository_id))
  end

  def build_source(attrs)
    source = @repository.state_sources.find_or_initialize_by(environment: attrs[:environment].to_s.strip)
    source.assign_attributes(attrs.except(:environment, :aws_account_id))
    source.aws_account = current_project.aws_accounts.find_by(id: attrs[:aws_account_id]) ||
                         source.aws_account || current_project.aws_accounts.order(:name).first
    source
  end

  def previous_state(source)
    [source.aws_account_id_was && AwsAccount.find(source.aws_account_id_was).slug, source.key_was]
  end

  def new_source
    @repository.state_sources.new(environment: current_environment,
                                  aws_account: current_project.aws_accounts.order(:name).first)
  end
end
