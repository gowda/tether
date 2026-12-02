# frozen_string_literal: true

# Decides whether a Google account may sign in to a workspace: the email is
# verified, its Workspace domain is one of the workspace's SSO domains, and
# the person has an active membership.
class SignIn
  Result = Struct.new(:ok, :user, :reason, keyword_init: true)
  TOKEN_PURPOSE = :tenant_sign_in

  def self.verifier
    Rails.application.message_verifier(TOKEN_PURPOSE)
  end

  def self.token_for(user, workspace)
    verifier.generate({ "user_id" => user.id, "workspace_id" => workspace.id }, expires_in: 60.seconds,
                                                                                purpose: TOKEN_PURPOSE)
  end

  # The user a token names, if it is valid for this workspace.
  def self.redeem(token, workspace)
    data = verifier.verified(token.to_s, purpose: TOKEN_PURPOSE)
    return unless data && data["workspace_id"] == workspace.id

    workspace.memberships.find_by(user_id: data["user_id"], status: "active")&.user
  end

  def initialize(workspace, auth)
    @workspace = workspace
    @auth = auth
  end

  def call
    return fail_with("unknown workspace") unless @workspace && @auth

    reason = refusal
    return fail_with(reason) if reason

    user = @workspace.active_member(email).user
    user.update!(name: info["name"], last_signed_in_at: Time.current)
    Result.new(ok: true, user: user)
  end

  private

  def refusal
    return "Google did not confirm the email address" unless raw_info["email_verified"].to_s == "true"
    return "Sign in with a Google Workspace account" if domain.blank?
    return "#{domain} is not a sign-in domain of #{@workspace.name}" unless @workspace.sso_domain?(domain)

    "#{email} is not a member of #{@workspace.name}" unless @workspace.active_member(email)
  end

  def info
    @auth["info"] || {}
  end

  def raw_info
    @auth.dig("extra", "raw_info") || {}
  end

  def email
    info["email"].to_s.downcase
  end

  # Google names the Workspace domain in hd; a personal account has none.
  def domain
    raw_info["hd"].to_s.strip.downcase
  end

  def fail_with(reason)
    Result.new(ok: false, reason: reason)
  end
end
