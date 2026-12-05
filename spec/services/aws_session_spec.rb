# frozen_string_literal: true

require "rails_helper"

RSpec.describe AwsSession do
  let(:account) do
    create_tenant.last.aws_accounts.create!(name: "Dev", region: "us-east-1", account_id: "111111111111")
  end

  it "refuses to construct AWS clients before the role is configured" do
    expect(Aws::STS::Client).not_to receive(:new)
    expect(Aws::S3::Client).not_to receive(:new)
    expect { described_class.new(account).s3 }.to raise_error(AwsSession::UnverifiedAccount)
  end

  it "uses only credentials for the matching account across two workspaces" do
    other = create_tenant(slug: "other").last.aws_accounts.create!(
      name: "Dev", region: account.region, account_id: "222222222222"
    )
    [account, other].each { |record| record.update!(role_arn: record.suggested_role_arn) }
    base = Aws::STS::Client.new(stub_responses: true)
    assumed = Aws::Credentials.new("test", "test")
    identity = Aws::STS::Client.new(stub_responses: { get_caller_identity: { account: account.account_id } })
    s3 = Aws::S3::Client.new(stub_responses: true)
    allow(Aws::STS::Client).to receive(:new).with(region: account.region).and_return(base)
    allow(Aws::STS::Client).to receive(:new).with(region: account.region, credentials: assumed).and_return(identity)
    [account, other].each do |record|
      expect(Aws::AssumeRoleCredentials).to receive(:new).with(
        role_arn: record.role_arn, external_id: record.external_id, role_session_name: "tether",
        duration_seconds: 3600, client: base
      ).and_return(assumed)
    end
    expect(Aws::S3::Client).to receive(:new).with(region: account.region, credentials: assumed).once.and_return(s3)

    expect(described_class.new(account).s3.list_buckets.buckets).to be_empty
    expect { described_class.new(other).s3 }.to raise_error(AwsSession::UnverifiedAccount, /expected 222222222222/)
  end
end
