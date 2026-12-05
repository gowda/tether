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

  def self.reauthorize_url(project, grant, return_to: "/repositories")
    state = Rails.application.message_verifier(STATE_PURPOSE).generate(
      { "project" => project.id, "return_to" => return_to, "installation" => grant.installation_id,
        "grant_id" => grant.id },
      expires_in: 15.minutes
    )
    query = { client_id: ENV.fetch("GITHUB_APP_CLIENT_ID"), state: state,
              redirect_uri: TenantHost.url(nil, "/github/setup") }
    "https://github.com/login/oauth/authorize?#{URI.encode_www_form(query)}"
  end

  # [project, path to return to], or nil when the token is forged or expired.
  def self.install_state(state)
    data = Rails.application.message_verifier(STATE_PURPOSE).verified(state.to_s)
    project = data.is_a?(Hash) && Project.find_by(id: data["project"])
    return unless project

    path = data["return_to"].to_s
    result = [project, path.match?(%r{\A/(?![/\\])}) ? path : "/repositories"]
    result.push(data["installation"], data.fetch("grant_id", 0)) if data["installation"]
    result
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
  def user_can_see?(installation_id, token)
    installations = pages("/user/installations", "installations", token)
    installations.any? { |installation| installation["id"] == installation_id.to_i }
  end

  def installation(installation_id)
    get("/app/installations/#{Integer(installation_id)}", jwt)
  end

  def user_repository_ids(installation_id, token)
    pages("/user/installations/#{Integer(installation_id)}/repositories", "repositories", token)
      .map { |repository| repository.fetch("id") }
  end

  def repositories(grant)
    return [] if grant.repository_ids.empty?

    token = access_token(grant.installation_id, grant.repository_ids)
    pages("/installation/repositories", "repositories", token).filter_map do |repo|
      next unless grant.repository_ids.include?(repo["id"])

      Repo.new(id: repo["id"], full_name: repo["full_name"], default_branch: repo["default_branch"],
               private: repo["private"])
    end
  end

  def installation_token(repository)
    grant = GithubInstallation.find_by(id: repository.github_grant_id, project_id: repository.project_id)
    unless grant && repository.github_id && grant.repository_ids.include?(repository.github_id)
      raise Tether::Error, "Connect this repository through the project's current GitHub installation"
    end

    access_token(grant.installation_id, [repository.github_id])
  end

  def user_token(code)
    uri = URI("https://github.com/login/oauth/access_token")
    response = Net::HTTP.post_form(uri, client_id: ENV.fetch("GITHUB_APP_CLIENT_ID"),
                                        client_secret: ENV.fetch("GITHUB_APP_CLIENT_SECRET"), code: code)
    token = URI.decode_www_form(response.body).to_h["access_token"]
    raise Tether::Error, "GitHub did not confirm who installed the app" if token.blank?

    token
  end

  private

  def pages(path, key, token)
    (1..).each_with_object([]) do |page, rows|
      batch = get("#{path}?per_page=100&page=#{page}", token).fetch(key)
      rows.concat(batch)
      break rows if batch.size < 100
    end
  end

  def access_token(installation_id, repository_ids)
    req = Net::HTTP::Post.new("/app/installations/#{Integer(installation_id)}/access_tokens")
    req["Content-Type"] = "application/json"
    req.body = { repository_ids: repository_ids, permissions: { contents: "read" } }.to_json
    request(req, jwt).fetch("token")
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
