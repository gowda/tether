# frozen_string_literal: true

require "rails_helper"
require "timeout"

RSpec.describe TrackedJob do
  self.use_transactional_tests = false

  it "enqueues another job while collection is waiting on AWS" do
    workspace, owner, project = create_tenant(slug: "slow-collection-#{SecureRandom.hex(4)}")
    account = project.aws_accounts.create!(name: "Dev", account_id: "111111111111")
    started = Queue.new
    release = Queue.new
    client = Aws::CostExplorer::Client.new(stub_responses: true)
    client.stub_responses(:get_cost_and_usage, lambda do |_context|
      started << true
      release.pop
      { results_by_time: [] }
    end)
    session = instance_double(AwsSession, cost_explorer: client)
    worker = Thread.new { CostJob.perform_now(account, session: session) }

    Timeout.timeout(3) do
      started.pop
      expect(DiscoveryJob.perform_later(AwsAccount.find(account.id))).to be_a(DiscoveryJob)
    end

    SourceDisconnect.new(AwsAccount.find(account.id)).call
    2.times { release << true }
    Timeout.timeout(3) { worker.value }
    expect(CostLine.where(project: project)).to be_empty
    expect(project.sync_runs).to be_empty
  ensure
    2.times { release << true } if release
    worker&.join
    Setting.where(project: project).delete_all if project
    workspace&.destroy!
    owner&.destroy!
  end
end
