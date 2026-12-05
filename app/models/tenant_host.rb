# frozen_string_literal: true

# Maps hosts to workspaces. The apex host (TETHER_HOST) serves sign-in; each
# workspace has <slug>.<TETHER_HOST>, as Sentry gives <org>.sentry.io.
module TenantHost
  module_function

  def base
    ENV.fetch("TETHER_HOST", "localhost")
  end

  def slug(host)
    host = host.to_s.downcase
    return nil if host == base || !host.end_with?(".#{base}")

    host.delete_suffix(".#{base}").presence
  end

  def apex?(host)
    host.to_s.downcase == base
  end

  def url(slug, path = "/")
    "#{scheme}://#{[slug, base].compact.join('.')}#{port}#{path}"
  end

  def scheme
    Rails.env.production? ? "https" : "http"
  end

  def port
    p = ENV["TETHER_PORT"].presence || (Rails.env.development? ? "3000" : nil)
    p ? ":#{p}" : ""
  end
end
