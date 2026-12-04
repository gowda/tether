# frozen_string_literal: true

# A full scan of a project: discovery for each account, then the state and
# code of each repository. A failed step is recorded on its run and
# the scan goes on.
class ScanJob < ApplicationJob
  def perform(project, run_ids)
    runs = project.sync_runs.where(id: run_ids).index_by(&:id)
    run_ids.each do |id|
      run = runs[id]
      step { collect(project, run) } if run
    end
  end

  private

  def collect(project, run)
    if run.kind == "discovery"
      account = project.aws_accounts.find_by(slug: run.subject)
      DiscoveryJob.perform_now(account, sync_run_id: run.id) if account
    else
      collect_repository(project.repositories.find_by(name: run.subject), run)
    end
  end

  def collect_repository(repository, run)
    return unless repository

    case run.kind
    when "state" then StateSyncJob.perform_now(repository, map_code: false, sync_run_id: run.id)
    when "history" then CodeHistoryJob.perform_now(repository, sync_run_id: run.id)
    end
  end

  def step
    yield
  rescue StandardError => e
    Rails.logger.warn("scan step failed: #{e.class}: #{e.message}")
  end
end
