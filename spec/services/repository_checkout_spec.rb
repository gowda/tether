# frozen_string_literal: true

require "rails_helper"

RSpec.describe RepositoryCheckout do
  it "removes remote worktrees on the worker without reusing paths across connections" do
    project = create_tenant.last
    old = project.repositories.create!(name: "acme/shop", github: "acme/shop")
    allow(GithubApp).to receive(:configured?).and_return(true)
    checkout = described_class.new(old)
    allow(checkout).to receive(:clone)
    old_path = nil
    expect do
      checkout.open do |path|
        old_path = path
        expect(File).to be_directory(path)
        raise Tether::Error, "fixture clone interrupted"
      end
    end.to raise_error(Tether::Error, "fixture clone interrupted")
    expect(File).not_to exist(old_path)

    old.destroy!
    replacement = project.repositories.create!(name: "acme/shop", github: "acme/shop")
    checkout = described_class.new(replacement)
    allow(checkout).to receive(:clone)
    checkout.open do |path|
      expect(path).not_to eq(old_path)
      expect(File).to be_directory(path)
    end
  end
end
