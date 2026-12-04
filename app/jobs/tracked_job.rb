# frozen_string_literal: true

# A job that records its run as a SyncRun, so the page can show progress
# and the outcome.
class TrackedJob < ApplicationJob
  class IndexCommitCancelled < StandardError; end
  class CollectionInputsChanged < IndexCommitCancelled; end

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
    run = with_source do |current|
      arguments.first.reload
      @collection_inputs = CollectionInputs.new(current)
      queued = runs.where(status: "queued")
      found = @sync_run_id ? queued.find_by(id: @sync_run_id) : queued.latest_first.first
      found || runs.create!
    end
    run&.run(&)
  rescue CollectionInputsChanged
    with_source { self.class.perform_later(*arguments) }
    nil
  rescue IndexCommitCancelled
    nil
  end

  def commit_source
    committed = with_source do |current|
      raise CollectionInputsChanged, "A source changed during collection" unless @collection_inputs.unchanged?(current)

      yield
      true
    end
    raise IndexCommitCancelled, "The source was disconnected during collection" unless committed
  end

  def with_source
    source = arguments.first
    SourceLock.synchronize(source.project_id) do
      current = source.class.find_by(id: source.id, project_id: source.project_id)
      yield current if current
    end
  end

  def runs
    project, kind, subject = run_target(*arguments)
    project.sync_runs.where(kind: kind, subject: subject)
  end
end
