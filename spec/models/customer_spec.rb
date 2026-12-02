require "rails_helper"

RSpec.describe Customer do
  it "explains a malformed address" do
    customer = described_class.new(name: "Shop", slug: "-shop")

    expect(customer).not_to be_valid
    expect(customer.errors.full_messages)
      .to include("Address must be 1 to 40 lowercase letters, digits or -, and not start or end with -")
  end

  it "explains a reserved address" do
    customer = described_class.new(name: "Admin", slug: "admin")

    expect(customer).not_to be_valid
    expect(customer.errors.full_messages).to include("Address must not be admin, which Tether reserves")
  end
end
