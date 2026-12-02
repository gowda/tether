# Runs every collector of the project: discovery and state for each
# account, then code history for each repository. Each run is recorded as
# queued first, so every status on the page shows it at once; the page
# updates in place.
class ScansController < ApplicationController
  KINDS = %w[discovery state history].freeze

  def create
    queue_runs
    ScanJob.perform_later(current_project)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: streams }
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
    subjects.each do |kind, subject|
      next if SyncRun.latest(current_project, kind, subject)&.running?

      current_project.sync_runs.create!(kind: kind, subject: subject)
    end
  end

  def streams
    runs = subjects.map { |kind, subject| SyncRun.latest(current_project, kind, subject) }
    ScansHelper::SCAN_BUTTONS.keys.map do |name|
      turbo_stream.replace(name, method: :morph, partial: "scans/button",
                                 locals: { name: name, project: current_project })
    end +
      current_project.aws_accounts.map do |account|
        turbo_stream.replace(helpers.dom_id(account, "discovery_row"), method: :morph, partial: "accounts/row_job",
                                                                       locals: { account: account, kind: "discovery" })
      end +
      runs.map do |run|
        turbo_stream.replace(run.dom_id, method: :morph, partial: "sync_runs/sync_run", locals: { sync_run: run })
      end
  end
end
