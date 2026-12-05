# frozen_string_literal: true

require "rails_helper"

RSpec.describe "GitHub connection" do
  include ActiveSupport::Testing::TimeHelpers

  let!(:tenant) { create_tenant }
  let(:project) { tenant[2] }
  let(:github) { instance_double(GithubApp) }
  let(:repos) do
    [GithubApp::Repo.new(id: 11, full_name: "acme/infra", default_branch: "main", private: true),
     GithubApp::Repo.new(id: 12, full_name: "acme/web", default_branch: "main", private: true)]
  end

  before do
    allow(GithubApp).to receive(:new).and_return(github)
    allow(github).to receive(:repositories).and_return(repos)
  end

  around do |example|
    keys = { "GITHUB_APP_ID" => "1", "GITHUB_APP_PRIVATE_KEY" => "key", "GITHUB_APP_SLUG" => "tether-test",
             "GITHUB_WEBHOOK_SECRET" => "hook-secret", "GITHUB_APP_CLIENT_ID" => "fixture-client" }
    old = keys.keys.index_with { |key| ENV.fetch(key, nil) }
    ENV.update(keys)
    example.run
  ensure
    ENV.update(old)
  end

  def install
    project.create_github_installation!(installation_id: 99, account_login: "acme",
                                        account_type: "Organization", repository_ids: [11, 12])
  end

  def turbo
    { "Accept" => Mime[:turbo_stream].to_s }
  end

  def event(type, action, **payload)
    body = { action: action, installation: { id: 99 }, **payload }.to_json
    signature = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', 'hook-secret', body)}"
    headers = { "X-Hub-Signature-256" => signature, "X-GitHub-Event" => type, "CONTENT_TYPE" => "application/json" }
    post "/github/webhooks", params: body, headers: headers
  end

  context "when signed in" do
    before { sign_in_to(tenant[0], tenant[1]) }

    it "offers to install the app before any repository can be connected" do
      get "/repositories"
      expect(response.body).to include("github.com/apps/tether-test/installations/new?state=")
    end

    context "with an application" do
      before do
        rules = "categories:\n  cache:\n    - tags: { managed_by: cache/infra }\n"
        project.set_setting(ProjectContext::CATEGORIES_KEY, rules)
      end

      it "offers the install in the dialog, returning to the application with the dialog open" do
        get "/apps/cache/repository"
        state = response.body[/state=([^"&]+)/, 1]
        expect(GithubApp.install_state(CGI.unescape(CGI.unescapeHTML(state)))).to eq([project, "/apps/cache?connect=1"])
      end

      it "connects a repository to the application in place" do
        install
        get "/apps/cache"
        expect(response.body).to include('src="/apps/cache/repository"')
        get "/apps/cache/repository"
        expect(response.body).to include('role="option"', 'data-value="acme/infra"', "Filter repositories",
                                         "Manage on GitHub")

        expect do
          post "/apps/cache/repository", params: { repository: "acme/infra" }, headers: turbo
        end.to have_enqueued_job(CodeHistoryJob)
        expect(response.body).to include('action="refresh"')
        expect(project.application_repositories.find_by!(application: "cache").repository.github).to eq("acme/infra")

        get "/apps/cache"
        expect(response.body).to include("described by the code in")
        expect(response.body).to include('src="/apps/cache/repository"')
        expect(response.body).not_to include('href="/apps/acme-infra"')
      end

      it "adds links in both directions without replacing or duplicating them" do
        install
        rules = "categories:\n  cache:\n    - arn: fixture-cache\n  web:\n    - arn: fixture-web\n"
        project.set_setting(ProjectContext::CATEGORIES_KEY, rules)
        links = [%w[cache acme/infra], %w[cache acme/web], %w[web acme/infra], %w[cache acme/infra]]
        links.each do |app, repo|
          post "/apps/#{app}/repository", params: { repository: repo }, headers: turbo
          expect(response).to have_http_status(:ok)
        end

        context = ProjectContext.new(project)
        expect(context.repositories_for("cache").map(&:name)).to eq(%w[acme/infra acme/web])
        expect(context.applications_for(project.repositories.find_by!(name: "acme/infra"))).to eq(%w[cache web])
        expect(project.application_repositories.count).to eq(3)

        get repositories_path
        cells = response.parsed_body.css("table.list tbody tr td:first-child")
        %w[acme/infra acme/web].each do |name|
          cell = cells.find { |element| element.text.strip.start_with?(name) }
          expect(cell.at_css('a[href="/apps/cache"]')["href"]).to eq(application_path("cache"))
        end
      end

      it "removes only the selected link and offers no removal for an implicit repository" do
        repository = project.repositories.create!(name: "fixture", local_path: "/tmp/fixture")
        implicit = project.repositories.create!(name: "cache", local_path: "/tmp/cache")
        link = project.application_repositories.create!(application: "cache", repository: repository)
        other = project.application_repositories.create!(application: "web", repository: repository)

        get application_path("cache")
        path = application_repository_link_path("cache", repository)
        expect(response.body).to include(path)
        expect(response.body).not_to include(application_repository_link_path("cache", implicit))

        delete path
        expect(response).to redirect_to(application_path("cache"))
        expect(ApplicationRepository.exists?(link.id)).to be(false)
        expect(ApplicationRepository.exists?(other.id)).to be(true)
        expect(Repository.exists?(repository.id)).to be(true)
      end

      it "says under the field when the repository is not one Tether can read" do
        install
        post "/apps/cache/repository", params: { repository: "acme/secret" }, headers: turbo
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("Tether can't read acme/secret")
        expect(project.application_repositories).to be_empty
      end
    end

    it "reports a revocation between the repository listing and the connection" do
      install
      allow(github).to receive(:repositories) do
        GithubGrant.revoke(99, repository_ids: [11])
        repos
      end

      post connect_repositories_path, params: { github_id: 11 }
      expect(response).to redirect_to(repositories_path)
      expect(flash[:alert]).to include("grant changed")
      expect(project.repositories).to be_empty
    end

    it "reports the same revocation in the application connection dialog" do
      install
      project.set_setting(ProjectContext::CATEGORIES_KEY, "categories:\n  cache:\n    - arn: arn:aws:s3:::fixture\n")
      allow(github).to receive(:repositories) do
        GithubGrant.revoke(99, repository_ids: [11])
        repos
      end

      post "/apps/cache/repository", params: { repository: "acme/infra" }, headers: turbo
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("grant changed")
      expect(project.application_repositories).to be_empty
    end

    it "lists the installation's repositories and connects one" do
      install
      get "/repositories"
      expect(response.body).to include("acme/infra", "acme/web")

      post connect_repositories_path, params: { github_id: 11 }
      repository = project.repositories.find_by!(github_id: 11)
      expect(repository).to have_attributes(name: "acme/infra", github: "acme/infra", default_branch: "main")

      get "/repositories"
      expect(response.body).not_to match(/name="github_id" value="11"/)
      expect(response.body).to match(/name="github_id" value="12"/)
    end
  end

  it "stores the installation when the person who installed it can see it" do
    state = GithubApp.install_url(project, return_to: "/apps/cache?connect=1")[/state=(.+)\z/, 1]
    allow(github).to receive(:user_token).with("code-1").and_return("user-token")
    allow(github).to receive(:user_can_see?).with("99", "user-token").and_return(true)
    allow(github).to receive(:user_repository_ids).with("99", "user-token").and_return([11, 12])
    allow(github).to receive(:installation).with("99").and_return("account" => { "login" => "acme",
                                                                                 "type" => "Organization" })

    host! "localhost"
    get github_setup_path(installation_id: 99, code: "code-1", state: CGI.unescape(state))
    expect(project.reload.github_installation).to have_attributes(installation_id: 99, account_login: "acme")
    expect(response).to redirect_to(%r{acme\.localhost.*/apps/cache\?connect=1})
  end

  it "reauthorizes an existing grant, retaining only repositories the user can still access" do
    previous = install
    keep = project.repositories.create!(name: "acme/infra", github: "acme/infra", github_id: 11)
    remove = project.repositories.create!(name: "acme/web", github: "acme/web", github_id: 12)
    sign_in_to(tenant[0], tenant[1])
    get repositories_path
    expect(response.body).to include("Reauthorize GitHub")
    url = GithubApp.reauthorize_url(project, previous)
    state = URI.decode_www_form(URI(url).query).to_h.fetch("state")

    allow(github).to receive(:user_token).with("reauthorize").and_return("new-token")
    allow(github).to receive(:user_can_see?).with(99, "new-token").and_return(true)
    allow(github).to receive(:user_repository_ids).with(99, "new-token").and_return([11, 13])
    allow(github).to receive(:installation).with(99).and_return("account" => { "login" => "acme", "type" => "User" })

    host! "localhost"
    get github_setup_path(state: state, code: "reauthorize")
    grant = project.reload.github_installation
    expect(grant.repository_ids).to eq([11, 13])
    expect(keep.reload.github_grant_id).to eq(grant.id)
    expect(Repository.exists?(remove.id)).to be(false)
  end

  it "keeps a partial revocation that arrives during reauthorization" do
    previous = install
    url = GithubApp.reauthorize_url(project, previous)
    state = URI.decode_www_form(URI(url).query).to_h.fetch("state")
    allow(github).to receive(:user_token).with("reauthorize").and_return("user-token")
    allow(github).to receive(:user_can_see?).with(99, "user-token").and_return(true)
    allow(github).to receive(:installation).with(99).and_return("account" => { "login" => "acme", "type" => "User" })
    allow(github).to receive(:user_repository_ids).with(99, "user-token") do
      travel_to(previous.updated_at + 1.second) { GithubGrant.revoke(99, repository_ids: [11]) }
      [11, 12]
    end

    host! "localhost"
    get github_setup_path(state: state, code: "reauthorize")
    expect(response).to have_http_status(:conflict)
    expect(response.body).to include("Start again")
    expect(project.reload.github_installation).to eq(previous)
    expect(previous.reload.repository_ids).to eq([12])
  end

  it "rejects reauthorization started before the current grant was installed" do
    previous = install
    url = GithubApp.reauthorize_url(project, previous)
    state = URI.decode_www_form(URI(url).query).to_h.fetch("state")
    GithubGrant.new(project).replace!(installation_id: 100, account_login: "new", account_type: "User")
    current = project.reload.github_installation
    allow(github).to receive(:user_token).with("late").and_return("old-token")
    allow(github).to receive(:user_can_see?).with(99, "old-token").and_return(true)
    allow(github).to receive(:user_repository_ids).with(99, "old-token").and_return([11])
    allow(github).to receive(:installation).with(99).and_return("account" => { "login" => "acme", "type" => "User" })

    host! "localhost"
    get github_setup_path(state: state, code: "late")
    expect(response).to have_http_status(:conflict)
    expect(response.body).to include("Start again")
    expect(project.reload.github_installation).to eq(current)
  end

  it "keeps the previous grant if another workspace owns the replacement" do
    previous = install
    other = create_tenant(slug: "other").last
    other.create_github_installation!(installation_id: 100, repository_ids: [15],
                                      account_login: "other", account_type: "User")
    state = GithubApp.install_url(project)[/state=(.+)\z/, 1]
    allow(github).to receive(:user_token).with("code-1").and_return("user-token")
    allow(github).to receive(:user_can_see?).with("100", "user-token").and_return(true)
    allow(github).to receive(:user_repository_ids).with("100", "user-token").and_return([15])
    allow(github).to receive(:installation).with("100")
                 .and_return("account" => { "login" => "other", "type" => "User" })

    host! "localhost"
    get github_setup_path(installation_id: 100, code: "code-1", state: CGI.unescape(state))
    expect(response).to have_http_status(:conflict)
    expect(project.reload.github_installation).to eq(previous)
  end

  it "refuses an install whose link has expired" do
    host! "localhost"
    get github_setup_path(installation_id: 99, code: "code-1", state: "forged")
    expect(response).to have_http_status(:bad_request)
    expect(project.reload.github_installation).to be_nil
  end

  it "forgets an installation that was removed on GitHub" do
    install
    body = { action: "deleted", installation: { id: 99 } }.to_json
    signature = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', 'hook-secret', body)}"

    headers = { "X-Hub-Signature-256" => signature, "X-GitHub-Event" => "installation",
                "CONTENT_TYPE" => "application/json" }
    post "/github/webhooks", params: body, headers: headers
    expect(response).to have_http_status(:no_content)
    expect(project.reload.github_installation).to be_nil
  end

  it "disconnects revoked repositories and prevents a paused collector from publishing" do
    grant = install
    repository = Repository.connect(project, repos.first, grant)
    kept = Repository.connect(project, repos.last, grant)
    checkout = instance_double(RepositoryCheckout)
    allow(RepositoryCheckout).to receive(:new).and_return(checkout)
    allow(checkout).to receive(:open) do |&continuation|
      2.times do
        event("installation_repositories", "removed", repositories_removed: [{ id: 11 }])
        expect(response).to have_http_status(:no_content)
      end
      continuation.call("/fixture/checkout")
    end
    mapper = instance_double(CodeMap)
    allow(CodeMap).to receive(:new).and_return(mapper)
    allow(mapper).to receive(:refresh) do |_path, commit:|
      commit.call { raise "Revoked collector published" }
    end

    CodeHistoryJob.perform_now(repository)
    expect(project.repositories.reload).to contain_exactly(kept)
    expect(grant.reload.repository_ids).to eq([12])
    event("installation", "suspend")
    expect(response).to have_http_status(:no_content)
    expect(project.repositories.reload).to be_empty
    expect(project.reload.github_installation).to be_nil
  end

  it "ignores a webhook without a valid signature" do
    post "/github/webhooks", params: "{}",
                             headers: { "X-Hub-Signature-256" => "sha256=bad", "CONTENT_TYPE" => "application/json" }
    expect(response).to have_http_status(:unauthorized)
  end
end
