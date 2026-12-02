# frozen_string_literal: true

# Reads the Terraform state of a repository, from each of its sources, then
# maps its code again so the state confirms the blocks it names.
class StateSyncJob < TrackedJob
  limits_concurrency key: ->(repository, **) { "state-#{repository.id}" }

  def perform(repository, map_code: true)
    track do |run|
      project_context = ProjectContext.new(repository.project)
      sessions = {}
      repository.state_sources.includes(:aws_account).find_each do |source|
        read(source, project_context, run, sessions)
      end
    end
    CodeHistoryJob.perform_later(repository) if map_code
  end

  private

  def run_target(repository, *)
    [repository.project, "state", repository.name]
  end

  def read(source, project_context, run, sessions)
    account = source.aws_account
    collector = Tether::Collectors::State.new(config: project_context.config,
                                              store: project_context.store, s3_client: nil)
    count = collector.load(project_context.config.account(account.slug), source.key, content(source, account, sessions))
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
