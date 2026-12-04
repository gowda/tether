# frozen_string_literal: true

# Reads state sources and commits each successful environment.
class StateCollection
  class StateSourcesFailed < StandardError; end

  def run(repository, run, commit:)
    @commit = commit
    project_context = ProjectContext.new(repository.project)
    sessions = {}
    failed = []
    repository.state_sources.includes(:aws_account).find_each do |source|
      next if source.upload?

      failed << source.environment unless read(source, project_context, run, sessions)
    end
    raise StateSourcesFailed, "Could not read state for #{failed.join(', ')}" if failed.any?
  end

  def enqueue_history(repository)
    CodeHistoryJob.perform_later(repository)
  end

  private

  def read(source, project_context, run, sessions)
    account = source.aws_account
    collector = Tether::Collectors::State.new(config: project_context.config,
                                              store: project_context.store, s3_client: nil)
    entries = Tether::StateFile.parse(content(source, account, sessions))
    count = persist_state(source) do
      loaded = collector.load_entries(project_context.config.account(account.slug), source.key, entries)
      source.update!(resources_count: loaded, read_at: Time.current, error: nil)
      loaded
    end
    run.say("#{source.environment}: #{count} resources in the state")
    true
  rescue Aws::Errors::ServiceError, Tether::Error, JSON::ParserError => e
    persist_state(source) { source.update!(error: failure(source, e), read_at: Time.current) }
    run.say("#{source.environment}: #{source.error}")
    false
  end

  def persist_state(source)
    result = nil
    @commit.call do
      current = StateSource.exists?(id: source.id, updated_at: source.updated_at)
      raise TrackedJob::IndexCommitCancelled, "The state source changed during collection" unless current

      result = yield
    end
    result
  end

  def content(source, account, sessions)
    session = sessions[account.id] ||= AwsSession.new(account)
    session.s3.get_object(bucket: source.bucket, key: source.object_key).body.read
  end

  def failure(source, error)
    case error
    when JSON::ParserError then "The file is not a Terraform state: it is not valid JSON."
    when Aws::Errors::ServiceError then "AWS did not return #{source.place} (#{error.code}: #{error.message})."
    else error.message
    end
  end
end
