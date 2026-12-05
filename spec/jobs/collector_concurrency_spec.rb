# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Collector concurrency" do
  it "serializes snapshots per account and extends every collector lease" do
    project = create_tenant.last
    first = project.aws_accounts.create!(name: "First", account_id: "111111111111")
    second = project.aws_accounts.create!(name: "Second", account_id: "222222222222")
    [CostJob, HealthJob].each do |job|
      expect(job.new(first).concurrency_key).to eq(job.new(first).concurrency_key)
      expect(job.new(first).concurrency_key).not_to eq(job.new(second).concurrency_key)
    end
    jobs = [CostJob, HealthJob, DiscoveryJob, StateSyncJob, CodeHistoryJob, DriftJob]
    expect(jobs.map(&:concurrency_duration)).to all(be >= 1.hour)
  end
end
