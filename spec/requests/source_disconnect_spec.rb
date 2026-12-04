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

  it "refreshes and removes one account without losing another inventory row with the same ARN" do
    first = project.aws_accounts.create!(name: "First", account_id: "111111111111")
    second = project.aws_accounts.create!(name: "Second", account_id: "222222222222")
    arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
    row = { arn: arn, service: "iam", resource_type: "iam:policy" }
    store = IndexStore.new(project)
    store.replace_inventory(first.slug, [row.merge(tags: { "Name" => "shared-first" })])
    store.replace_inventory(second.slug, [row.merge(tags: { "Name" => "shared-second" })])
    store.replace_inventory(first.slug, [row.merge(tags: { "Name" => "shared-refreshed" })])

    get search_path, params: { q: "shared-" }
    expect(response).to have_http_status(:ok)
    items = ProjectContext.new(project).items
    expect(items.map(&:name)).to contain_exactly("shared-refreshed", "shared-second")
    items.each do |item|
      get resource_for_path(item.key)
      expect(response).to have_http_status(:ok)
    end

    delete account_path(first)

    expect(store.inventory.pluck("account", "arn")).to eq([[second.slug, arn]])
    get resource_for_path(arn)
    expect(response).to have_http_status(:ok)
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
