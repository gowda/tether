# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProjectSummary do
  let(:project) { create_tenant.last }
  let(:east) { project.aws_accounts.create!(name: "East", account_id: "111111111111") }
  let(:west) { project.aws_accounts.create!(name: "West", account_id: "222222222222") }
  let(:arn) { "arn:aws:ecs:us-east-1:111111111111:service/test/sample" }

  before do
    project.set_setting(ProjectContext::CATEGORIES_KEY, "categories:\n  Sample:\n    - tags: { application: sample }")
    resource = { arn: arn, region: "us-east-1", service: "ecs",
                 resource_type: "ecs:service", tags: { "application" => "sample" } }
    IndexStore.new(project).replace_inventory(east.slug, [resource])
  end

  def summary
    described_class.new(ProjectContext.new(project), environment: nil).application("Sample")
  end

  def signal(account, target, kind: "unavailable")
    HealthSignal.create!(project: project, account: account.slug, arn: target,
                         kind: kind, severity: "warning", message: "Fixture signal")
  end

  it "scopes unavailable results to the application's resources, accounts and regions" do
    project.sync_runs.create!(kind: "health", subject: east.slug, status: "succeeded")
    signal(east, "health:#{east.slug}:alarms:us-west-2")
    signal(west, "health:#{west.slug}:discovery")
    signal(west, arn)
    hint = signal(east, arn, kind: "tasks")

    expect(summary.health).to eq(:healthy)
    expect(summary.signals).to contain_exactly(hint)

    regional = signal(east, "health:#{east.slug}:alarms:us-east-1")
    expect(summary.health).to eq(:unavailable)
    regional.destroy!

    unavailable = signal(east, arn)
    expect(summary.health).to eq(:unavailable)
    expect(summary.signals).to contain_exactly(hint)
    unavailable.destroy!

    signal(east, "health:#{east.slug}:discovery")
    expect(summary.health).to eq(:unavailable)
  end

  it "has no health status for an application without resources" do
    report = described_class.new(ProjectContext.new(project), environment: nil)
    expect(report.application("Empty").health).to be_nil
  end

  it "requires a successful health sample for an application's account" do
    project.sync_runs.create!(kind: "health", subject: west.slug, status: "succeeded")
    project.sync_runs.create!(kind: "health", subject: east.slug, status: "failed")
    expect(summary.health).to eq(:unavailable)
  end
end
