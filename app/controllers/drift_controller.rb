# frozen_string_literal: true

# Resources whose live state differs from their code, from the last
# refresh-only plan of each repository.
class DriftController < ApplicationController
  def index
    return unless Rails.configuration.x.drift_detection

    @findings = DriftFinding.where(project: current_project).order(:repository, :address)
    @findings = @findings.where(environment: current_environment) if current_environment
    @selected = @findings.find_by(id: params[:id]) || @findings.first
    @repositories = current_project.repositories.order(:name)
  end

  def check
    return redirect_to(drift_path) unless Rails.configuration.x.drift_detection

    current_project.repositories.each { |repository| DriftJob.perform_later(repository, current_environment) }
    redirect_to drift_path
  end
end
