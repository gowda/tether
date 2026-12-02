# frozen_string_literal: true

# The apex host: where a person finds or creates a workspace, and the one place
# Google sends sign-ins back to. After sign-in it hands the session to the
# workspace's subdomain with a token that lives for a minute.
class ApexController < ActionController::Base # rubocop:disable Rails/ApplicationController
  layout "plain"
  before_action :require_apex

  def show; end

  def new_workspace
    @signup = WorkspaceSignup.new
    @dev_sign_in = SessionsController.dev_sign_in?
  end

  # The final step after Google sign-in: choose the address.
  def workspace_address
    return redirect_to(new_apex_workspace_path) unless session[:signup]

    @signup = WorkspaceSignup.new(session[:signup])
    @signup.slug = @signup.suggested_slug
  end

  def create_workspace
    if SessionsController.dev_sign_in?
      create_dev_workspace
    else
      create_verified_workspace
    end
  end

  def find
    slug = params[:slug].to_s.strip.downcase
    workspace = Workspace.find_by(slug: slug)
    if workspace
      redirect_to workspace.url, allow_other_host: true
    else
      flash.now[:alert] = "No workspace named #{slug}."
      render :show, status: :not_found
    end
  end

  def login
    @workspace = Workspace.find_by!(slug: params.expect(:tenant).to_s)
    session.delete("signup_name")
    session[:tenant] = @workspace.slug
  end

  def callback
    auth = request.env["omniauth.auth"]
    signup_name = session.delete("signup_name")
    return start_signup(auth, signup_name) if signup_name.present?

    workspace = Workspace.find_by(slug: session.delete(:tenant))
    result = SignIn.new(workspace, auth).call
    return redirect_to(apex_failure_path(reason: result.reason)) unless result.ok

    redirect_to claim_url(workspace, result.user), allow_other_host: true
  end

  def failure
    @reason = params[:reason].presence || params[:message].presence || "sign-in failed"
  end

  private

  def start_signup(auth, name)
    identity = GoogleIdentity.new(auth)
    return redirect_to(apex_failure_path(reason: identity.refusal)) if identity.refusal

    session[:signup] = { "name" => name, "email" => identity.email, "domain" => identity.domain }
    redirect_to apex_workspace_address_path
  end

  def create_dev_workspace
    @dev_sign_in = true
    @signup = WorkspaceSignup.new(params.expect(workspace_signup: %i[name slug email]))
    return render(:new_workspace, status: :unprocessable_content) unless @signup.save

    redirect_to @signup.workspace.url("/session/new"), allow_other_host: true
  end

  def create_verified_workspace
    return redirect_to(new_apex_workspace_path) unless session[:signup]

    @signup = WorkspaceSignup.new(session[:signup].merge("slug" => params.dig(:workspace_signup, :slug)))
    return render(:workspace_address, status: :unprocessable_content) unless @signup.save

    session.delete(:signup)
    redirect_to claim_url(@signup.workspace, @signup.owner), allow_other_host: true
  end

  def claim_url(workspace, user)
    workspace.url("/session/claim?token=#{CGI.escape(SignIn.token_for(user, workspace))}")
  end

  def require_apex
    head :not_found unless TenantHost.apex?(request.host)
  end
end
