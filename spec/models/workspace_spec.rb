# frozen_string_literal: true

require "rails_helper"

RSpec.describe Workspace do
  it "explains a malformed address" do
    workspace = described_class.new(name: "Shop", slug: "-shop")

    expect(workspace).not_to be_valid
    expect(workspace.errors.full_messages)
      .to include("Address must be 1 to 40 lowercase letters, digits or -, and not start or end with -")
  end

  it "explains a reserved address" do
    workspace = described_class.new(name: "Admin", slug: "admin")

    expect(workspace).not_to be_valid
    expect(workspace.errors.full_messages).to include("Address must not be admin, which Tether reserves")
  end
end
