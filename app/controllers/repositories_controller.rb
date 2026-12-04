# frozen_string_literal: true

# Terraform repositories of the current project: picked from the Tether
# GitHub App installation, or, in development, a local checkout.
class RepositoriesController < ApplicationController
  before_action :set_repository, only: %i[edit update destroy history]
  before_action :require_development, only: %i[new create]

  def index
    @repositories = current_project.repositories.order(:name)
    @installation = current_project.github_installation
    @available = available_repositories if @installation
  end

  def new
    @repository = current_project.repositories.new(terraform_dir: ".")
  end

  def edit; end

  def create
    @repository = current_project.repositories.new(repository_params(%i[name local_path terraform_dir branches_text]))
    if SourceLock.synchronize(current_project.id) { @repository.save }
      redirect_to repositories_path
    else
      render :new, status: :unprocessable_content
    end
  end

  # Connects one repository of the installation, as GitHub names it.
  def connect
    installation = current_project.github_installation
    return redirect_to(repositories_path) unless installation

    repo = GithubApp.new.repositories(installation)
                    .find { |r| r.id == params.expect(:github_id).to_i }
    Repository.connect(current_project, repo, installation) if repo
    redirect_to repositories_path
  rescue Repository::GrantChanged, ActiveRecord::RecordInvalid => e
    redirect_to repositories_path, alert: e.message
  end

  def update
    fields = @repository.github_id ? %i[terraform_dir branches_text] : %i[name local_path terraform_dir branches_text]
    saved = SourceLock.synchronize(current_project.id) { @repository.update(repository_params(fields)) }
    if saved
      redirect_to repositories_path
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    SourceDisconnect.new(@repository).call
    redirect_to repositories_path
  end

  def history
    CodeHistoryJob.perform_later(@repository)
    redirect_to repositories_path
  end

  private

  def available_repositories
    connected = @repositories.filter_map { |repo| repo.github_id if repo.github_grant_id == @installation.id }
    GithubApp.new.repositories(@installation).reject { |repo| connected.include?(repo.id) }
  rescue Tether::Error => e
    @github_error = "GitHub did not list the repositories of this installation (#{e.message}). Try again shortly."
    []
  end

  def require_development
    redirect_to repositories_path unless Rails.env.local?
  end

  def set_repository
    @repository = current_project.repositories.find(params.expect(:id))
  end

  def repository_params(fields)
    permitted = params.expect(repository: fields)
    text = permitted.delete(:branches_text)
    permitted[:branches] = BranchList.parse(text) unless text.nil?
    permitted
  end
end
