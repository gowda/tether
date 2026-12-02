# Reads the Terraform state of a repository, from each of its sources, then
# maps its code again so the state confirms the blocks it names.
class StateSyncJob < TrackedJob
  limits_concurrency key: ->(repository, **) { "state-#{repository.id}" }

  def perform(repository, map_code: true)
    track(repository.project, "state", repository.name) do |run|
      workspace = Workspace.new(repository.project)
      sessions = {}
      repository.state_sources.includes(:aws_account).find_each do |source|
        read(source, workspace, run, sessions)
      end
    end
    CodeHistoryJob.perform_later(repository) if map_code
  end

  private

  def read(source, workspace, run, sessions)
    account = source.aws_account
    collector = Tether::Collectors::State.new(config: workspace.config, store: workspace.store, s3_client: nil)
    count = collector.load(workspace.config.account(account.slug), source.key, content(source, account, sessions))
    source.update!(resources_count: count, read_at: Time.current, error: nil)
    run.say("#{source.environment}: #{count} resources in the state")
  rescue Aws::Errors::ServiceError, Tether::Error, JSON::ParserError => e
    source.update!(error: failure(source, e), read_at: Time.current)
    run.say("#{source.environment}: #{source.error}")
  end

  def content(source, account, sessions)
    return source.content if source.upload?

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
