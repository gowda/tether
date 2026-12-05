# frozen_string_literal: true

require "rails_helper"

RSpec.describe CollectionInputs do
  it "ignores added accounts and grant changes, and notices edited or removed inputs" do
    project = create_tenant.last
    account = project.aws_accounts.create!(name: "Dev", account_id: "111111111111")
    repository = project.repositories.create!(name: "shop", local_path: "/tmp/shop")
    inputs = described_class.new(repository)

    project.aws_accounts.create!(name: "QA", account_id: "222222222222")
    repository.update!(github_grant_id: 42)
    expect(inputs.unchanged?(repository.reload)).to be(true)
    repository.update!(name: "renamed")
    expect(inputs.unchanged?(repository.reload)).to be(false)
    repository.update!(name: "shop", default_branch: "release")
    expect(inputs.unchanged?(repository.reload)).to be(false)
    repository.update!(default_branch: nil)
    account.update!(region: "us-west-2")
    expect(inputs.unchanged?(repository.reload)).to be(false)
    account.destroy!
    expect(inputs.unchanged?(repository.reload)).to be(false)
  end
end
