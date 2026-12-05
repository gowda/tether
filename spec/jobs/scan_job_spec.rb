# frozen_string_literal: true

require "rails_helper"

RSpec.describe ScanJob do
  it "claims only its assigned state run, records partial failure, and continues to history" do
    project = create_tenant.last
    account = project.aws_accounts.create!(name: "Fixture", account_id: "111111111111")
    repository = project.repositories.create!(name: "fixture", local_path: "/tmp/fixture")
    %w[develop production].each do |environment|
      repository.state_sources.create!(aws_account: account, environment: environment,
                                       bucket: "fixture-state", object_key: "#{environment}.tfstate")
    end
    assigned = project.sync_runs.create!(kind: "state", subject: repository.name)
    unassigned = project.sync_runs.create!(kind: "state", subject: repository.name)
    history = project.sync_runs.create!(kind: "history", subject: repository.name)
    client = Aws::S3::Client.new(stub_responses: true, region: "us-east-1")
    client.stub_responses(:get_object, lambda { |context|
      expect(assigned.reload.status).to eq("running")
      context.params[:key] == "develop.tfstate" ? { body: '{"version":4,"resources":[]}' } : "AccessDenied"
    })
    allow(AwsSession).to receive(:new).with(account).and_return(instance_double(AwsSession, s3: client))
    expect(CodeHistoryJob).to receive(:perform_now).with(repository, sync_run_id: history.id)

    described_class.perform_now(project, [assigned.id, history.id])
    expect(assigned.reload).to have_attributes(status: "failed", error: /Could not read state for production/)
    expect(unassigned.reload.status).to eq("queued")
    expect(repository.state_sources.find_by!(environment: "develop").reload.error).to be_nil
    expect(assigned.log).to include("develop: 0 resources in the state")
  end

  it "resumes only the unfinished runs of a restarted scan" do
    project = create_tenant.last
    account = project.aws_accounts.create!(name: "Fixture", account_id: "111111111111")
    assigned = %w[succeeded running queued].map do |status|
      repository = project.repositories.create!(name: status, local_path: "/tmp/fixture")
      repository.state_sources.create!(aws_account: account, environment: "develop",
                                       bucket: "fixture-state", object_key: "#{status}.tfstate")
      project.sync_runs.create!(kind: "state", subject: repository.name, status: status, updated_at: 3.hours.ago)
    end
    client = Aws::S3::Client.new(stub_responses: true, region: "us-east-1")
    client.stub_responses(:get_object, body: '{"version":4,"resources":[]}')
    allow(AwsSession).to receive(:new).with(account).and_return(instance_double(AwsSession, s3: client))

    ActiveJob::Base.execute(described_class.new(project, assigned.map(&:id)).serialize)

    expect(client.api_requests.map { |request| request[:params][:key] }).to eq(%w[running.tfstate queued.tfstate])
    expect(assigned.map { |run| run.reload.status }).to eq(%w[succeeded succeeded succeeded])
    expect(project.sync_runs.count).to eq(3)
  end
end
