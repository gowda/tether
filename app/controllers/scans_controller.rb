# frozen_string_literal: true

# Runs every collector of the project: discovery and state for each
# account, then code history for each repository. Each run is recorded as
# queued first, so every status on the page shows it at once; the page
# updates in place.
class ScansController < ApplicationController
  def create
    @runs = queue_runs
    ScanJob.perform_later(current_project, @runs.map(&:id)) if @runs.any?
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
    SourceLock.synchronize(current_project.id) do
      subjects.filter_map do |kind, subject|
        runs = current_project.sync_runs.where(kind: kind, subject: subject)
        runs.create! unless runs.active_collection.exists?
      end
    end
  end
end
