# frozen_string_literal: true

# Connects a repository to one application from the application's page: a
# dialog lists what the Tether GitHub App can read, and saving links it in
# place. Without an installation, the dialog offers the install and the
# install returns to this application with the dialog open.
class ApplicationRepositoriesController < ApplicationController
  before_action :set_application

  def new
    @installation = current_project.github_installation
    @choices = choices if @installation
  end

  def create
    @installation = current_project.github_installation or return render_form
    @choices = choices
    @chosen = params[:repository].to_s.strip
    repo = @choices.find { |r| r.full_name.casecmp?(@chosen) }
    return render_form unless repo

    link = current_project.application_repositories.find_or_initialize_by(application: @name)
    link.update!(repository: Repository.connect(current_project, repo, @installation))
    render turbo_stream: turbo_stream.refresh(request_id: nil)
  rescue Repository::GrantChanged => e
    @github_error = e.message
    render_form
  end

  private

  # The dialog's frame again, with the message under the field.
  def render_form
    render :new, formats: :html, status: :unprocessable_content
  end

  def set_application
    @name = project_context.application_named(params[:slug]) or raise ActiveRecord::RecordNotFound
  end

  def choices
    GithubApp.new.repositories(@installation).sort_by { |repo| repo.full_name.downcase }
  rescue Tether::Error => e
    @github_error = "GitHub did not list the repositories Tether can read (#{e.message}). Try again shortly."
    []
  end
end
