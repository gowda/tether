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

  def track(sync_run_id: nil, &)
    run = with_source { |current| claim_run(current, sync_run_id) }
    run&.run(&)
  rescue CollectionInputsChanged
    with_source { requeue }
    nil
  rescue IndexCommitCancelled
    nil
  end

  def claim_run(current, sync_run_id)
    arguments.first.reload
    @collection_inputs = CollectionInputs.new(current)
    assigned_id = sync_run_id || @sync_run_id
    run = runs.find_by(id: assigned_id, status: %w[queued running]) if assigned_id
    run ||= runs.new unless sync_run_id
    run&.update!(status: "running", started_at: Time.current)
    run
  end

  def requeue
    options = arguments.last
    if options.is_a?(Hash) && options.key?(:sync_run_id)
      self.class.perform_later(*arguments[0...-1], **options.except(:sync_run_id))
    else
      self.class.perform_later(*arguments)
    end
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
