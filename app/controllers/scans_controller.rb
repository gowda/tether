# frozen_string_literal: true

# Runs every collector of the project: discovery and state for each
# account, then code history for each repository. Each run is recorded as
# queued first, so every status on the page shows it at once; the page
# updates in place.
class ScansController < ApplicationController
  def create
    @runs = QueueScan.new(current_project).run
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to accounts_path }
    end
  end
end
