# frozen_string_literal: true

# Reads health hints: alarms in ALARM, services short of their desired
# tasks, messages waiting in dead-letter queues.
class HealthController < ApplicationController
  def refresh
    current_project.aws_accounts.each { |account| HealthJob.perform_later(account) }
    redirect_back_or_to root_path
  end
end
