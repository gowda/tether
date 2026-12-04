# frozen_string_literal: true

# Replaces or removes a state source and schedules the index refresh.
class StateSourceChanges
  attr_reader :source

  def initialize(repository, project_context)
    @repository = repository
    @project = project_context.project
    @store = project_context.store
  end

  def replace(attrs)
    SourceLock.synchronize(@project.id) { replace_source(attrs) }
  end

  def remove(id)
    SourceLock.synchronize(@project.id) do
      source = @repository.state_sources.find(id)
      @store.replace_state(source.aws_account.slug, source.key, [])
      source.destroy!
      CodeHistoryJob.perform_later(@repository)
    end
  end

  private

  def replace_source(attrs)
    @source = build_source(attrs)
    previous = previous_state(@source)
    return :unprocessable_content unless save_source

    current = [@source.aws_account.slug, @source.key]
    @store.replace_state(*previous, []) if previous.all? && previous != current
    StateSyncJob.perform_later(@repository)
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

  def build_source(attrs)
    source = @repository.state_sources.find_or_initialize_by(environment: attrs[:environment].to_s.strip)
    source.assign_attributes(attrs.except(:environment, :aws_account_id))
    source.aws_account = @project.aws_accounts.find_by(id: attrs[:aws_account_id]) ||
                         source.aws_account || @project.aws_accounts.order(:name).first
    source
  end

  def previous_state(source)
    [source.aws_account_id_was && AwsAccount.find(source.aws_account_id_was).slug, source.key_was]
  end
end
