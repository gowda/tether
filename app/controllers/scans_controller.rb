# Runs every collector of the project: discovery and state for each
# account, then code history for each repository. Each run is recorded as
# queued first, so every status on the page shows it at once; the page
# updates in place.
class ScansController < ApplicationController
  KINDS = %w[discovery state history].freeze

  def create
    @runs = queue_runs
    ScanJob.perform_later(current_project)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to accounts_path }
    end
  end

  private

  def subjects
    current_project.aws_accounts.map { |account| ["discovery", account.slug] } +
      current_project.repositories.flat_map do |repository|
        [(["state", repository.name] if repository.state_sources.exists?), ["history", repository.name]].compact
      end
  end

  def queue_runs
    subjects.map do |kind, subject|
      run = SyncRun.latest(current_project, kind, subject)
      run&.running? ? run : current_project.sync_runs.create!(kind: kind, subject: subject)
    end
  end
end
