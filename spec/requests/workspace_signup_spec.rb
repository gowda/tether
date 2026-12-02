# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Workspace sign-up" do
  before { host! "localhost" }

  def google_auth(email: "owner@shop.example", hosted_domain: "shop.example", verified: true)
    OmniAuth::AuthHash.new(provider: "google_oauth2", uid: "1", info: { email: email, name: "Owner" },
                           extra: { raw_info: { email_verified: verified.to_s, hd: hosted_domain } })
  end

  def sign_up_with_google(name, auth)
    OmniAuth.config.mock_auth[:google_oauth2] = auth
    post "/auth/google_oauth2", params: { signup_name: name }
    follow_redirect!
  end

  around do |example|
    OmniAuth.config.test_mode = true
    example.run
  ensure
    OmniAuth.config.mock_auth[:google_oauth2] = nil
    OmniAuth.config.test_mode = false
  end

  it "links to the form from the workspace finder" do
    get "/"
    expect(response.body).to include(new_apex_workspace_path)
  end

  context "with Google sign-in" do
    it "asks for the name and Google sign-in, not an email" do
      get new_apex_workspace_path
      expect(response.body).to include("Sign in with Google")
      expect(response.body).not_to include("Owner email")
    end

    it "suggests the address from the Workspace domain after sign-in" do
      sign_up_with_google("Shop Online", google_auth)

      expect(response).to redirect_to(apex_workspace_address_path)
      follow_redirect!
      expect(response.body).to include('value="shop"')
    end

    it "creates the workspace with the chosen address and signs the owner in" do
      sign_up_with_google("Shop Online", google_auth)
      post apex_workspaces_path, params: { workspace_signup: { slug: "shop-online" } }

      workspace = Workspace.find_by!(slug: "shop-online")
      expect(workspace).to have_attributes(name: "Shop Online", sso_domains: ["shop.example"])
      expect(workspace.active_member("owner@shop.example").role).to eq("owner")
      expect(response.location).to start_with("http://shop-online.localhost/session/claim?token=")
    end

    it "refuses a personal Google account" do
      sign_up_with_google("Shop", google_auth(email: "owner@gmail.com", hosted_domain: nil))

      refusal = GoogleIdentity.new(google_auth(hosted_domain: nil)).refusal
      expect(response).to redirect_to(apex_failure_path(reason: refusal))
      expect(Workspace.count).to eq(0)
    end

    it "keeps the existing workspace when the address is taken" do
      workspace, = create_tenant(slug: "shop")
      sign_up_with_google("Shop", google_auth)
      post apex_workspaces_path, params: { workspace_signup: { slug: "shop" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Address has already been taken")
      expect(workspace.memberships.count).to eq(1)
    end

    it "sends a visitor without a Google sign-in back to the start" do
      get apex_workspace_address_path
      expect(response).to redirect_to(new_apex_workspace_path)
    end
  end

  context "with the development sign-in" do
    before { allow(SessionsController).to receive(:dev_sign_in?).and_return(true) }

    it "takes a typed owner email" do
      get new_apex_workspace_path
      expect(response.body).to include("Owner email")
    end

    it "creates the workspace and sends the owner to its sign-in page" do
      post apex_workspaces_path, params: { workspace_signup: { name: "Shop", email: "owner@shop.example" } }

      expect(response).to redirect_to("http://shop.localhost/session/new")
      expect(Workspace.find_by!(slug: "shop").active_member("owner@shop.example")).to be_present
    end
  end

  it "is not served on a workspace subdomain" do
    create_tenant
    host! "acme.localhost"
    get "/workspaces/new"
    expect(response).not_to have_http_status(:ok)
  end
end
