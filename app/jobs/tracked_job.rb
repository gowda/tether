# A job that records its run as a SyncRun, so the page can show progress
# and the outcome.
class TrackedJob < ApplicationJob
  private

  def track(project, kind, subject, &)
    run = project.sync_runs.where(kind: kind, subject: subject, status: "queued").latest_first.first ||
          project.sync_runs.create!(kind: kind, subject: subject)
    run.run(&)
  end
end
