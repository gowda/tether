# frozen_string_literal: true

require "rails_helper"

RSpec.describe CostJob do
  let(:account) do
    create_tenant.last.aws_accounts.create!(name: "Dev", account_id: "111111111111")
  end
  let(:client) { Aws::CostExplorer::Client.new(stub_responses: true) }
  let(:session) { instance_double(AwsSession, cost_explorer: client) }

  def page(key, token: nil)
    month = Date.current.beginning_of_month
    {
      next_page_token: token,
      results_by_time: [{
        time_period: { start: month.to_s, end: month.next_month.to_s },
        groups: [{ keys: [key], metrics: { "UnblendedCost" => { amount: "10", unit: "USD" } } }]
      }]
    }.compact
  end

  it "reads every page in both dimensions" do
    client.stub_responses(:get_cost_and_usage, [
                            page("S3", token: "services"), page("SQS"),
                            page("managed_by$uploads", token: "tags"), page("managed_by$jobs")
                          ])
    described_class.perform_now(account, session: session)
    expect(CostLine.where(project: account.project).pluck(:dimension, :key)).to contain_exactly(
      %w[service S3], %w[service SQS], %w[managed_by uploads], %w[managed_by jobs]
    )
  end

  it "commits even when an unrelated repository is disconnected during collection" do
    repository = account.project.repositories.create!(name: "independent", local_path: "/tmp/fixture")
    client.stub_responses(:get_cost_and_usage,
                          lambda do |_|
                            SourceDisconnect.new(repository).call
                            page("S3")
                          end, page("managed_by$shop"))
    described_class.perform_now(account, session: session)

    expect(CostLine.where(project: account.project).count).to eq(2)
  end

  it "requeues collection if the account region changes during the run" do
    client.stub_responses(:get_cost_and_usage, lambda do |_|
      AwsAccount.find(account.id).update!(region: "us-west-2")
      page("S3")
    end)
    allow(AwsSession).to receive(:new).with(account).and_return(session)
    expect { described_class.perform_now(account) }.to have_enqueued_job(described_class).with(account)

    expect(CostLine.where(project: account.project)).to be_empty

    expect(SyncRun.latest_finished(account.project, "cost", account.slug).error).to include("source changed")
  end

  it "keeps the previous snapshot if a later page fails" do
    old = CostLine.create!(project: account.project, account: account.slug, month: Date.current.beginning_of_month,
                           dimension: "service", key: "EC2", amount: 30, unit: "USD")
    client.stub_responses(:get_cost_and_usage,
                          [page("S3"), page("managed_by$uploads", token: "tags"), "AccessDeniedException"])

    expect { described_class.perform_now(account, session: session) }.to raise_error(Aws::Errors::ServiceError)
    expect(CostLine.where(project: account.project)).to contain_exactly(old)
  end
end
