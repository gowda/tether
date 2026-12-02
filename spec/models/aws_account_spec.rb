# frozen_string_literal: true

require "rails_helper"

RSpec.describe AwsAccount do
  let(:project) { create_tenant[2] }

  def add(name, account_id)
    project.aws_accounts.create!(name: name, account_id: account_id)
  end

  it "accepts any name and makes a slug from it" do
    expect(add("Acme Production", "111111111111").slug).to eq("acme-production")
  end

  it "makes a different slug when the slug is taken" do
    add("Develop", "111111111111")
    expect(add("develop!", "222222222222").slug).to eq("develop-2")
  end

  it "keeps the slug when the name changes" do
    account = add("Develop", "111111111111")
    account.update!(name: "Development")
    expect(account.reload.slug).to eq("develop")
  end

  it "explains a wrong account ID" do
    account = project.aws_accounts.new(name: "develop", account_id: "1234")

    expect(account).not_to be_valid
    expect(account.errors.full_messages).to include("Account must be the 12 digits of the AWS account ID")
  end
end
