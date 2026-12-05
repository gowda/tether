# frozen_string_literal: true

# Reads the Terraform state of a repository, from each of its sources, then
# maps its code again so the state confirms the blocks it names.
class StateSyncJob < TrackedJob
  limits_concurrency key: ->(repository, **) { "state-#{repository.id}" }, duration: COLLECTION_LIMIT

  def perform(repository, map_code: true, sync_run_id: nil)
    collection = StateCollection.new
    completed = track(sync_run_id: sync_run_id) do |run|
      collection.run(repository, run, commit: method(:commit_source))
    end
    collection.enqueue_history(repository) if completed && map_code
  end

  private

  def run_target(repository, *)
    [repository.project, "state", repository.name]
  end
end
