# frozen_string_literal: true

# Reads health hints for an account: alarms in ALARM, ECS services running
# fewer tasks than they want, and dead-letter queues with messages.
class HealthJob < TrackedJob
  limits_concurrency key: ->(account, *) { "health-#{account.id}" }, duration: COLLECTION_LIMIT

  def perform(account, session: AwsSession.new(account))
    track do |run|
      signals = AccountHealth.new(account, session).signals
      commit_source do
        HealthSignal.transaction do
          HealthSignal.where(project: account.project, account: account.slug).delete_all
          signals.each { |signal| HealthSignal.create!(project: account.project, account: account.slug, **signal) }
        end
      end
      run.say("#{signals.size} health hints")
    end
  end

  private

  def run_target(account, *)
    [account.project, "health", account.slug]
  end
end
