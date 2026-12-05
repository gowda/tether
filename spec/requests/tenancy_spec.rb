# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Tenancy" do
  let!(:tenant) { create_tenant }
  let(:workspace) { tenant[0] }
  let(:owner) { tenant[1] }

  it "does not route the jobs dashboard" do
    sign_in_to(tenant[0], tenant[1])
    get "/jobs"
    expect(response).to have_http_status(:not_found)
  end

  it "serves the workspace finder on the apex host" do
    host! "localhost"
    get "/"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("workspace")
  end

  it "answers 404 for an unknown subdomain" do
    host! "nobody.localhost"
    get "/"
    expect(response).to have_http_status(:not_found)
  end

  it "sends a visitor to sign in" do
    host! "acme.localhost"
    get "/"
    expect(response).to redirect_to(new_session_path)
  end

  it "signs a member in with a fresh token" do
    sign_in_to(workspace, owner)
    expect(response).to redirect_to(root_path)
    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  it "does not let a token for one workspace open another" do
    other, = create_tenant(slug: "globex")
    host! "globex.localhost"
    get claim_session_path(token: SignIn.token_for(owner, workspace))
    expect(response).to redirect_to(new_session_path)
    get "/"
    expect(response).to redirect_to(new_session_path)
    expect(other.memberships.count).to eq(1)
  end

  it "keeps a suspended member out" do
    sign_in_to(workspace, owner)
    workspace.memberships.find_by(user: owner).update!(status: "suspended")
    get "/"
    expect(response).to redirect_to(new_session_path)
  end
end
