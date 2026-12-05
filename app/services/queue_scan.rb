# frozen_string_literal: true

# Reserves runs for a scan and enqueues the job that owns them.
class QueueScan
  def initialize(project)
    @project = project
  end

  def run
    runs = queue_runs
    ScanJob.perform_later(@project, runs.map(&:id)) if runs.any?
    runs
  end

  private

  def subjects
    @project.aws_accounts.map { |account| ["discovery", account.slug] } +
      @project.repositories.flat_map do |repository|
        [(["state", repository.name] if repository.state_sources.exists?), ["history", repository.name]].compact
      end
  end

  def queue_runs
    SourceLock.synchronize(@project.id) do
      subjects.filter_map do |kind, subject|
        runs = @project.sync_runs.where(kind: kind, subject: subject)
        runs.create! unless runs.active_collection.exists?
      end
    end
  end
end
