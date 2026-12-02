# frozen_string_literal: true

# A job that records its run as a SyncRun, so the page can show progress
# and the outcome.
class TrackedJob < ApplicationJob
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
      @sync_run_id = runs.create!.id
    end
    throw :abort unless @sync_run_id
  end

  def track(&)
    with_source do
      queued = runs.where(status: "queued")
      run = @sync_run_id ? queued.find_by(id: @sync_run_id) : queued.latest_first.first
      (run || runs.create!).run(&)
    end
  end

  def with_source
    source = arguments.first
    SourceLock.synchronize(source.project_id) do
      next unless source.class.exists?(id: source.id, project_id: source.project_id)

      source.reload
      yield
    end
  end

  def runs
    project, kind, subject = run_target(*arguments)
    project.sync_runs.where(kind: kind, subject: subject)
  end
end
