# frozen_string_literal: true

# The person behind a Google sign-in that starts a new workspace. Only a
# Google Workspace account names a company domain (hd), and that domain
# becomes the sign-in domain of the workspace.
class GoogleIdentity
  def initialize(auth)
    @auth = auth || {}
  end

  def email
    @auth.dig("info", "email").to_s.downcase
  end

  def domain
    @auth.dig("extra", "raw_info", "hd").to_s.downcase
  end

  def refusal
    return "Google did not confirm the email address" unless verified?

    "Sign in with a Google Workspace account. A personal Google account has no company domain." if domain.empty?
  end

  private

  def verified?
    @auth.dig("extra", "raw_info", "email_verified").to_s == "true"
  end
end
