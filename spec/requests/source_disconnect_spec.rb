# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Disconnecting sources" do
  let(:tenant) { create_tenant }
  let(:project) { tenant.last }
  let(:other) { create_tenant(slug: "other").last }

  before { sign_in_to(tenant[0], tenant[1]) }

  it "removes only the disconnected account's data and stops a stale job" do
    account = load_shop(project)
    load_shop(other)
    run = DiscoveryJob.perform_later(account)

    delete account_path(account)

    expect(response).to redirect_to(accounts_path)
    expect(InventoryItem.where(project: project)).to be_empty
    expect(StateResource.where(project: project)).to be_empty
    expect(InventoryItem.where(project: other)).not_to be_empty
    expect(StateResource.where(project: other)).not_to be_empty
    expect(project.sync_runs).to be_empty
    expect(Aws::STS::Client).not_to receive(:new)
    run.perform_now
    expect(InventoryItem.where(project: project)).to be_empty
  end

  it "keeps independent discovery and other workspaces' state when removing a repository" do
    load_shop(project)
    load_shop(other)

    delete repository_path(project.repositories.sole)

    expect(response).to redirect_to(repositories_path)
    expect(StateResource.where(project: project)).to be_empty
    expect(StateResource.where(project: other)).not_to be_empty
    expect(InventoryItem.where(project: project)).not_to be_empty
  end
end
