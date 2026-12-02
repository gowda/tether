# Decides whether a Google account may sign in to a customer: the email is
# verified, its Workspace domain is one of the customer's SSO domains, and
# the person has an active membership.
class SignIn
  Result = Struct.new(:ok, :user, :reason, keyword_init: true)
  TOKEN_PURPOSE = :tenant_sign_in

  def self.verifier
    Rails.application.message_verifier(TOKEN_PURPOSE)
  end

  def self.token_for(user, customer)
    verifier.generate({ "user_id" => user.id, "customer_id" => customer.id }, expires_in: 60.seconds,
                                                                              purpose: TOKEN_PURPOSE)
  end

  # The user a token names, if it is valid for this customer.
  def self.redeem(token, customer)
    data = verifier.verified(token.to_s, purpose: TOKEN_PURPOSE)
    return unless data && data["customer_id"] == customer.id

    customer.memberships.find_by(user_id: data["user_id"], status: "active")&.user
  end

  def initialize(customer, auth)
    @customer = customer
    @auth = auth
  end

  def call
    return fail_with("unknown workspace") unless @customer && @auth

    reason = refusal
    return fail_with(reason) if reason

    user = @customer.active_member(email).user
    user.update!(name: info["name"], last_signed_in_at: Time.current)
    Result.new(ok: true, user: user)
  end

  private

  def refusal
    return "Google did not confirm the email address" unless raw_info["email_verified"].to_s == "true"
    return "#{domain} is not a sign-in domain of #{@customer.name}" unless @customer.sso_domain?(domain)

    "#{email} is not a member of #{@customer.name}" unless @customer.active_member(email)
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
    raw_info["hd"].presence || email.split("@").last
  end

  def fail_with(reason)
    Result.new(ok: false, reason: reason)
  end
end
