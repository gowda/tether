# frozen_string_literal: true

# A job that records its run as a SyncRun, so the page can show progress
# and the outcome.
class TrackedJob < ApplicationJob
  class IndexCommitCancelled < StandardError; end

  COLLECTION_LIMIT = 2.hours

  before_enqueue :queue_run

  def serialize
    super.merge("sync_run_id" => @sync_run_id)
  end

  def deserialize(job_data)
    super
    @sync_run_id = job_data["sync_run_id"]
  end

  private

  def queue_run
    with_source do
      arguments.first.reload
      @sync_run_id = runs.create!.id
    end
    throw :abort unless @sync_run_id
  end

  def track(&)
    run = with_source do
      arguments.first.reload
      @index_generation = generation
      queued = runs.where(status: "queued")
      found = @sync_run_id ? queued.find_by(id: @sync_run_id) : queued.latest_first.first
      found || runs.create!
    end
    run&.run(&)
  rescue IndexCommitCancelled
    nil
  end

  def commit_source
    committed = with_source do
      raise IndexCommitCancelled, "A source changed during collection" unless generation == @index_generation

      yield
      true
    end
    raise IndexCommitCancelled, "The source was disconnected during collection" unless committed
  end

  def generation
    SourceLock.generation(arguments.first.project_id)
  end

  def with_source
    source = arguments.first
    SourceLock.synchronize(source.project_id) do
      yield if source.class.exists?(id: source.id, project_id: source.project_id)
    end
  end

  def runs
    project, kind, subject = run_target(*arguments)
    project.sync_runs.where(kind: kind, subject: subject)
  end
end
