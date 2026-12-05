# frozen_string_literal: true

require "rails_helper"

RSpec.describe GithubApp do
  it "finds a user installation after the first page" do
    app = described_class.new
    first = (1..100).map { |id| { "id" => id } }
    allow(app).to receive(:get).with("/user/installations?per_page=100&page=1", "user-token")
                               .and_return("installations" => first)
    allow(app).to receive(:get).with("/user/installations?per_page=100&page=2", "user-token")
                               .and_return("installations" => [{ "id" => 101 }])

    expect(app.user_can_see?("101", "user-token")).to be(true)
  end

  it "scopes checkout to the current workspace grant and numeric repository" do
    project = create_tenant.last
    other = create_tenant(slug: "other").last
    grant = project.create_github_installation!(installation_id: 99, repository_ids: [11],
                                                account_login: "acme", account_type: "User")
    other_grant = other.create_github_installation!(installation_id: 100, repository_ids: [11],
                                                    account_login: "other", account_type: "User")
    repo = project.repositories.create!(name: "acme/infra", github: "acme/infra", github_id: 11,
                                        github_grant_id: grant.id)
    app = described_class.new
    allow(app).to receive(:jwt).and_return("app-token")
    expect(app).to receive(:request).once do |request, token|
      expect(request.path).to eq("/app/installations/99/access_tokens")
      expect(JSON.parse(request.body)).to eq("repository_ids" => [11], "permissions" => { "contents" => "read" })
      expect(token).to eq("app-token")
      { "token" => "repo-token" }
    end

    expect(app.installation_token(repo)).to eq("repo-token")
    repo.github_grant_id = other_grant.id
    expect { app.installation_token(repo) }.to raise_error(Tether::Error, /current GitHub installation/)
    repo.github_grant_id = grant.id
    grant.destroy!
    expect { app.installation_token(repo) }.to raise_error(Tether::Error, /current GitHub installation/)
  end
end
