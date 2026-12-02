# frozen_string_literal: true

# Sign-in on a workspace's subdomain. Google sign-in runs on the apex host
# and comes back here with a one-minute token.
class SessionsController < ApplicationController
  skip_before_action :require_member
  layout "plain"

  def new
    @login_url = TenantHost.url(nil, "/login?tenant=#{current_workspace.slug}")
    @dev_sign_in = self.class.dev_sign_in?
  end

  def claim
    user = SignIn.redeem(params[:token], current_workspace)
    return redirect_to(new_session_path, alert: "That sign-in link has expired. Try again.") unless user

    reset_session
    session[:user_id] = user.id
    redirect_to root_path
  end

  # Development only: sign in as the first owner without Google.
  def dev
    return head(:not_found) unless self.class.dev_sign_in?

    owner = current_workspace.memberships.where(status: "active").order(:created_at).first&.user
    return redirect_to(new_session_path, alert: "This workspace has no members.") unless owner

    reset_session
    session[:user_id] = owner.id
    redirect_to root_path
  end

  def destroy
    reset_session
    redirect_to new_session_path, notice: "Signed out."
  end

  def self.dev_sign_in?
    Rails.env.development? && ENV["TETHER_DEV_SIGN_IN"] == "1"
  end
end
