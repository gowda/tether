# frozen_string_literal: true

# Lists every resource of an account, and its running ECS tasks, through
# the account's read-only role.
class DiscoveryJob < TrackedJob
  limits_concurrency key: ->(account, *) { "discovery-#{account.id}" }, duration: COLLECTION_LIMIT

  def perform(account, session: AwsSession.new(account), sync_run_id: nil)
    track(sync_run_id: sync_run_id) do |run|
      DiscoveryCollection.new.run(account, session, run, commit: method(:commit_source))
    end
  end

  private

  def run_target(account, *)
    [account.project, "discovery", account.slug]
  end
end
