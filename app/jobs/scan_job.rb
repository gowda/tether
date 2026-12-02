# frozen_string_literal: true

# A full scan of a project: discovery for each account, then the state and
# code of each repository. A failed step is recorded on its run and
# the scan goes on.
class ScanJob < ApplicationJob
  def perform(project)
    project.aws_accounts.each do |account|
      step { DiscoveryJob.perform_now(account) }
    end
    project.repositories.each do |repository|
      step { StateSyncJob.perform_now(repository, map_code: false) } if repository.state_sources.exists?
      step { CodeHistoryJob.perform_now(repository) }
    end
  end

  private

  def step
    yield
  rescue StandardError => e
    Rails.logger.warn("scan step failed: #{e.class}: #{e.message}")
  end
end
