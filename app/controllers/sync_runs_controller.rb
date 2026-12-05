# frozen_string_literal: true

# The log of one background run, on a page of its own so a long log never
# stretches the table it was started from. A running log grows in place.
class SyncRunsController < ApplicationController
  def show
    @run = SyncRun.where(project: current_project).find(params.expect(:id))
    @title = "#{@run.kind.humanize} of #{run_subject}"
  end

  private

  def run_subject
    return @run.subject unless SyncRun::ACCOUNT_JOBS.include?(@run.kind)

    current_project.aws_accounts.find_by(slug: @run.subject)&.name || @run.subject
  end
end
