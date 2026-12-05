# frozen_string_literal: true

require "rails_helper"

RSpec.describe WorkspaceSignup do
  it "creates the workspace with the owner's email domain and an owner membership" do
    signup = described_class.new(name: "Shop Online", email: " Owner@Shop.Example ")

    expect(signup.save).to be(true)
    workspace = signup.workspace
    expect(workspace).to have_attributes(slug: "shop", sso_domains: ["shop.example"])
    membership = workspace.memberships.sole
    expect(membership).to have_attributes(role: "owner", status: "active")
    expect(membership.user.email).to eq("owner@shop.example")
  end

  it "takes the slug from the company part of the email, not the name" do
    signup = described_class.new(name: "Acme Retail", email: "owner@shop.co.example")

    expect(signup.save).to be(true)
    expect(signup.workspace.slug).to eq("shop")
  end

  it "uses the slug given instead of the email" do
    signup = described_class.new(name: "Shop Inc", slug: "Shop", email: "owner@shop.example")

    expect(signup.save).to be(true)
    expect(signup.workspace.slug).to eq("shop")
  end

  it "reuses a user who already exists" do
    user = User.create!(email: "owner@shop.example")
    signup = described_class.new(name: "Shop", email: "owner@shop.example")

    expect(signup.save).to be(true)
    expect(signup.workspace.memberships.sole.user).to eq(user)
  end

  it "refuses an invalid email" do
    signup = described_class.new(name: "Shop", email: "owner")

    expect(signup.save).to be(false)
    expect(signup.errors[:email]).not_to be_empty
    expect(Workspace.count).to eq(0)
  end

  it "refuses a slug that is taken and creates nothing" do
    Workspace.create!(name: "Shop", slug: "shop")
    signup = described_class.new(name: "Shop", email: "owner@shop.example")

    expect(signup.save).to be(false)
    expect(signup.errors.full_messages_for(:slug)).to include("Address has already been taken")
    expect(User.count).to eq(0)
  end

  it "uses the Workspace domain from Google for the sign-in domain and the slug" do
    signup = described_class.new(name: "Shop", email: "owner@mail.shop.example", domain: "shop.example")

    expect(signup.save).to be(true)
    expect(signup.workspace).to have_attributes(slug: "shop", sso_domains: ["shop.example"])
    expect(signup.owner.email).to eq("owner@mail.shop.example")
  end
end
