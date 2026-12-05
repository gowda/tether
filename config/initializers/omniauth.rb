# frozen_string_literal: true

# Google sign-in runs on the apex host only. The client ID and secret come
# from the environment (Secrets Manager when hosted).
Rails.application.config.middleware.use OmniAuth::Builder do
  provider :google_oauth2, ENV.fetch("GOOGLE_CLIENT_ID", nil), ENV.fetch("GOOGLE_CLIENT_SECRET", nil),
           scope: "openid,email,profile", prompt: "select_account"
end
OmniAuth.config.allowed_request_methods = %i[post]
OmniAuth.config.on_failure = proc { |env| ApexController.action(:failure).call(env) }

# OmniAuth keeps only query parameters for the callback. The name of a new
# workspace comes in the form body, so the session carries it.
OmniAuth.config.before_request_phase = proc do |env|
  name = Rack::Request.new(env).POST["signup_name"].to_s.strip
  env["rack.session"]["signup_name"] = name if name.present?
end
