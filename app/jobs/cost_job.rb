# frozen_string_literal: true

# Reads the last three months of cost for an account from Cost Explorer, by
# service and by the managed_by tag.
class CostJob < TrackedJob
  limits_concurrency key: ->(account, *) { "cost-#{account.id}" }, duration: COLLECTION_LIMIT

  def perform(account, session: AwsSession.new(account))
    track do |run|
      CostCollection.new.run(account, session, run, commit: method(:commit_source))
    end
  end

  private

  def run_target(account, *)
    [account.project, "cost", account.slug]
  end
end
