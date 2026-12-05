# frozen_string_literal: true

class ApplicationController < ActionController::Base
  allow_browser versions: :modern

  before_action :resolve_tenant
  before_action :require_member

  helper_method :current_workspace, :current_user, :current_project, :current_environment, :environments,
                :project_context

  private

  attr_reader :current_workspace

  def resolve_tenant
    slug = TenantHost.slug(request.host)
    return redirect_to(apex_root_url, allow_other_host: true) if slug.nil?

    @current_workspace = Workspace.find_by(slug: slug)
    render("tenants/unknown", status: :not_found, layout: "plain") unless @current_workspace
  end

  def apex_root_url
    TenantHost.url(nil, "/")
  end

  def current_user
    return @current_user if defined?(@current_user)

    user = User.find_by(id: session[:user_id])
    @current_user = user if user && current_workspace&.memberships&.exists?(user: user, status: "active")
  end

  def require_member
    redirect_to new_session_path unless current_user
  end

  def current_project
    @current_project ||= current_workspace.projects.find_by(id: session[:project_id]) ||
                         current_workspace.projects.order(:created_at).first ||
                         current_workspace.projects.create!(name: "Default")
  end

  # Environments come from Terraform state, state sources and repository branches.
  def environments
    @environments ||= (StateResource.where(project: current_project).distinct.pluck(:environment) +
                       StateSource.where(repository: current_project.repositories).distinct.pluck(:environment) +
                       current_project.repositories.flat_map { |repository| repository.branches.keys }).uniq.sort
  end

  def current_environment
    @current_environment ||= begin
      session[:environment] = params[:env] if params[:env].present? && environments.include?(params[:env])
      environments.include?(session[:environment]) ? session[:environment] : environments.first
    end
  end

  def project_context
    @project_context ||= ProjectContext.new(current_project)
  end

  def require_project
    redirect_to new_account_path, notice: "Add an AWS account to start." unless current_project&.aws_accounts&.any?
  end
end
