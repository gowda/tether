# frozen_string_literal: true

require "rails_helper"

RSpec.describe StateSyncJob do
  let(:project) { create_tenant.last }
  let(:repository) { project.repositories.create!(name: "fixture", local_path: "/tmp/fixture") }

  it "enqueues a replacement without queuing history when collection inputs change" do
    account = project.aws_accounts.create!(name: "Fixture", account_id: "111111111111")
    repository.state_sources.create!(aws_account: account, environment: "develop",
                                     bucket: "fixture-state", object_key: "fixture.tfstate")
    s3 = Aws::S3::Client.new(stub_responses: true, region: "us-east-1")
    s3.stub_responses(:get_object, lambda { |_context|
      repository.update!(terraform_dir: "new-folder")
      { body: '{"version":4,"resources":[]}' }
    })
    allow(AwsSession).to receive(:new).with(account).and_return(instance_double(AwsSession, s3: s3))

    expect { described_class.perform_now(repository) }.to have_enqueued_job(described_class).with(repository)
    expect(CodeHistoryJob).not_to have_been_enqueued
  end

  it "queues history after a successful sync only when mapping is requested" do
    expect do
      described_class.perform_now(repository, map_code: false)
    end.not_to have_enqueued_job(CodeHistoryJob)

    expect { described_class.perform_now(repository) }.to have_enqueued_job(CodeHistoryJob).with(repository)
  end
end
