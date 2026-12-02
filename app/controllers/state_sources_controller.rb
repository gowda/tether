# The Terraform state of a repository, one source per environment. Optional:
# it confirms the blocks that the code alone could not pin to one resource.
class StateSourcesController < ApplicationController
  before_action :set_repository

  def index
    @source = new_source
  end

  # Adding a source for an environment replaces the earlier one.
  def create
    source = build_source(params.expect(state_source: %i[environment aws_account_id file bucket object_key]))
    previous = [source.aws_account_id_was && AwsAccount.find(source.aws_account_id_was).slug, source.key_was]
    return render_section(source, status: :unprocessable_content) unless source.save

    current = [source.aws_account.slug, source.key]
    project_context.store.replace_state(*previous, []) if previous.all? && previous != current
    read_state
    render_section(new_source)
  end

  def destroy
    source = @repository.state_sources.find(params.expect(:id))
    project_context.store.replace_state(source.aws_account.slug, source.key, [])
    source.destroy!
    CodeHistoryJob.perform_later(@repository)
    render_section(new_source)
  end

  private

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

  def new_source
    @repository.state_sources.new(environment: current_environment,
                                  aws_account: current_project.aws_accounts.order(:name).first)
  end

  def read_state
    current_project.sync_runs.create!(kind: "state", subject: @repository.name)
    StateSyncJob.perform_later(@repository)
  end

  def render_section(source, status: :ok)
    respond_to do |format|
      format.turbo_stream do
        locals = { repository: @repository, source: source }
        stream = turbo_stream.replace(
          helpers.dom_id(@repository, :state), method: :morph, partial: "state_sources/section", locals: locals
        )
        render turbo_stream: stream, status: status
      end
      format.html { redirect_to repository_state_sources_path(@repository) }
    end
  end
end
