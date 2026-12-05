# frozen_string_literal: true

# Reads the code of a repository: which AWS resources its blocks describe,
# then where each block in state is, and every commit that touched it, on
# each environment branch.
class CodeHistoryJob < TrackedJob
  limits_concurrency key: ->(repository, *) { "history-#{repository.id}" }, duration: COLLECTION_LIMIT

  def perform(repository, sync_run_id: nil)
    track(sync_run_id: sync_run_id) do |run|
      CodeHistoryCollection.new.run(repository, run, commit: method(:commit_source))
    end
  end

  private

  def run_target(repository, *)
    [repository.project, "history", repository.name]
  end
end
