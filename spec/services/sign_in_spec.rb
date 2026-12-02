# frozen_string_literal: true

require "rails_helper"

RSpec.describe SignIn do
  let!(:tenant) { create_tenant }
  let(:workspace) { tenant[0] }

  def auth(email, verified: true, hosted_domain: "acme.example")
    { "info" => { "email" => email, "name" => "A Person" },
      "extra" => { "raw_info" => { "email_verified" => verified.to_s, "hd" => hosted_domain }.compact } }
  end

  it "signs in an active member from an SSO domain" do
    expect(described_class.new(workspace, auth("owner@acme.example")).call.ok).to be(true)
  end

  it "refuses an otherwise valid email without a Workspace domain" do
    result = described_class.new(workspace, auth("owner@acme.example", hosted_domain: nil)).call
    expect(result.ok).to be(false)
    expect(result.reason).to include("Google Workspace")
  end

  it "refuses an unverified email" do
    expect(described_class.new(workspace, auth("owner@acme.example", verified: false)).call.ok).to be(false)
  end

  it "refuses a domain the workspace did not list" do
    result = described_class.new(workspace, auth("owner@acme.example", hosted_domain: "other.example")).call
    expect(result.reason).to include("not a sign-in domain")
  end

  it "refuses someone who is not a member" do
    expect(described_class.new(workspace, auth("stranger@acme.example")).call.reason).to include("not a member")
  end

  it "redeems a token only for its workspace" do
    other, = create_tenant(slug: "globex")
    token = described_class.token_for(tenant[1], workspace)
    expect(described_class.redeem(token, other)).to be_nil
    expect(described_class.redeem(token, workspace)).to eq(tenant[1])
  end
end
