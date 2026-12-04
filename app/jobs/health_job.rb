# frozen_string_literal: true

# Reads health hints for an account: alarms in ALARM, ECS services running
# fewer tasks than they want, and dead-letter queues with messages.
class HealthJob < TrackedJob
  limits_concurrency key: ->(account, *) { "health-#{account.id}" }, duration: COLLECTION_LIMIT

  def perform(account, session: AwsSession.new(account))
    track do |run|
      HealthCollection.new.run(account, session, run, commit: method(:commit_source))
    end
  end

  private

  def run_target(account, *)
    [account.project, "health", account.slug]
  end
end
