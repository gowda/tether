# frozen_string_literal: true

require "rails_helper"

RSpec.describe AccountHealth do
  let(:account) do
    create_tenant.last.aws_accounts.create!(name: "Dev", account_id: "111111111111", region: "us-east-1")
  end

  def inventory(arn, type, details = {})
    InventoryItem.create!(project: account.project, account: account.slug, arn: arn, resource_type: type,
                          region: arn.split(":")[3], details: details, service: type.split(":").first)
  end

  it "uses full ECS identities, checks both alarm types and reads queues in their own regions" do
    prefix = "arn:aws:ecs:us-west-2:111111111111:service"
    short = inventory("#{prefix}/cluster-a/shop", "ecs:service", "desired" => 3, "running" => 1)
    inventory("#{prefix}/cluster-b/shop", "ecs:service", "desired" => 3, "running" => 3)
    queue = inventory("arn:aws:sqs:us-west-2:111111111111:shop-dlq", "sqs:queue")
    east = Aws::CloudWatch::Client.new(stub_responses: true)
    west = Aws::CloudWatch::Client.new(stub_responses: true)
    west.stub_responses(:describe_alarms, {
                          metric_alarms: [{ alarm_name: "Metric", alarm_arn: "metric-arn" }],
                          composite_alarms: [{ alarm_name: "Composite", alarm_arn: "composite-arn" }]
                        })
    sqs = Aws::SQS::Client.new(stub_responses: true)
    sqs.stub_responses(:get_queue_attributes, "AccessDenied")
    session = instance_double(AwsSession)
    allow(session).to receive(:cloudwatch).with("us-east-1").and_return(east)
    allow(session).to receive(:cloudwatch).with("us-west-2").and_return(west)
    allow(session).to receive(:sqs).with("us-west-2").and_return(sqs)

    signals = described_class.new(account, session).signals
    expect(signals.filter_map { |signal| signal[:arn] if signal[:kind] == "tasks" }).to eq([short.arn])
    expect(signals.filter_map { |signal| signal[:arn] if signal[:kind] == "alarm" })
      .to contain_exactly("metric-arn", "composite-arn")
    expect(signals).to include(a_hash_including(arn: queue.arn, kind: "unavailable"))
  end
end
