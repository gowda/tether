# frozen_string_literal: true

require "net/http"
require "openssl"

# The Tether GitHub App: installing it, listing what an installation can
# read, and short-lived tokens. Its keys come from the environment
# (Secrets Manager when hosted); each installation token expires within an
# hour. Nothing is stored but the installation ID.
class GithubApp
  API = "https://api.github.com"
  STATE_PURPOSE = :github_install

  Repo = Struct.new(:id, :full_name, :default_branch, :private, keyword_init: true)

  def self.configured?
    %w[GITHUB_APP_ID GITHUB_APP_PRIVATE_KEY GITHUB_APP_SLUG].all? { |key| ENV[key].present? }
  end

  # GitHub's install page, carrying a short-lived token that names the
  # project and the page to return to after the install.
  def self.install_url(project, return_to: "/repositories")
    state = Rails.application.message_verifier(STATE_PURPOSE)
                 .generate({ "project" => project.id, "return_to" => return_to }, expires_in: 15.minutes)
    "https://github.com/apps/#{ENV.fetch('GITHUB_APP_SLUG')}/installations/new?state=#{CGI.escape(state)}"
  end

  # [project, path to return to], or nil when the token is forged or expired.
  def self.install_state(state)
    data = Rails.application.message_verifier(STATE_PURPOSE).verified(state.to_s)
    project = data.is_a?(Hash) && Project.find_by(id: data["project"])
    return unless project

    path = data["return_to"].to_s
    [project, path.match?(%r{\A/(?![/\\])}) ? path : "/repositories"]
  end

  def self.manage_url(installation)
    if installation.account_type == "Organization"
      "https://github.com/organizations/#{installation.account_login}/settings/installations/" \
        "#{installation.installation_id}"
    else
      "https://github.com/settings/installations/#{installation.installation_id}"
    end
  end

  def self.valid_webhook?(body, signature)
    secret = ENV["GITHUB_WEBHOOK_SECRET"].to_s
    return false if secret.empty? || signature.blank?

    expected = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, body)}"
    ActiveSupport::SecurityUtils.secure_compare(expected, signature)
  end

  # Proves that the person who installed the app can see the installation:
  # the code from GitHub's redirect becomes their token, and their
  # installations must include it.
  def user_can_see?(installation_id, code)
    token = user_token(code)
    installations = get("/user/installations?per_page=100", token).fetch("installations")
    installations.any? { |installation| installation["id"] == installation_id.to_i }
  end

  def installation(installation_id)
    get("/app/installations/#{Integer(installation_id)}", jwt)
  end

  def repositories(installation_id)
    token = access_token(installation_id)
    (1..).each_with_object([]) do |page, repos|
      batch = get("/installation/repositories?per_page=100&page=#{page}", token).fetch("repositories")
      repos.concat(batch.map do |r|
        Repo.new(id: r["id"], full_name: r["full_name"], default_branch: r["default_branch"], private: r["private"])
      end)
      break repos if batch.size < 100
    end
  end

  def installation_token(repository)
    installation = get("/repos/#{repository}/installation", jwt)
    access_token(installation.fetch("id"))
  end

  private

  def access_token(installation_id)
    post("/app/installations/#{Integer(installation_id)}/access_tokens", jwt).fetch("token")
  end

  def user_token(code)
    uri = URI("https://github.com/login/oauth/access_token")
    response = Net::HTTP.post_form(uri, client_id: ENV.fetch("GITHUB_APP_CLIENT_ID"),
                                        client_secret: ENV.fetch("GITHUB_APP_CLIENT_SECRET"), code: code)
    token = URI.decode_www_form(response.body).to_h["access_token"]
    raise Tether::Error, "GitHub did not confirm who installed the app" if token.blank?

    token
  end

  def jwt
    now = Time.now.to_i
    header = { alg: "RS256", typ: "JWT" }
    payload = { iat: now - 60, exp: now + 540, iss: ENV.fetch("GITHUB_APP_ID") }
    signing_input = [header, payload].map { |part| base64url(part.to_json) }.join(".")
    key = OpenSSL::PKey::RSA.new(ENV.fetch("GITHUB_APP_PRIVATE_KEY").gsub("\\n", "\n"))
    "#{signing_input}.#{base64url(key.sign(OpenSSL::Digest.new('SHA256'), signing_input))}"
  end

  def base64url(data)
    Base64.urlsafe_encode64(data, padding: false)
  end

  def get(path, token) = request(Net::HTTP::Get.new(path), token)
  def post(path, token) = request(Net::HTTP::Post.new(path), token)

  def request(req, token)
    req["Authorization"] = "Bearer #{token}"
    req["Accept"] = "application/vnd.github+json"
    req["X-GitHub-Api-Version"] = "2022-11-28"
    uri = URI(API)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(req) }
    raise Tether::Error, "GitHub #{req.method} #{req.path}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)
  end
end
