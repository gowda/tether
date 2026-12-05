# frozen_string_literal: true

require "aws-sdk-ecs"

RSpec.describe Tether::Collectors::EcsTasks do
  let(:cluster) { "arn:aws:ecs:us-east-1:111111111111:cluster/main" }
  let(:task_arn) { "arn:aws:ecs:us-east-1:111111111111:task/main/0123456789abcdef" }
  let(:client) do
    Aws::ECS::Client.new(stub_responses: {
                           list_tasks: [{ task_arns: [task_arn], next_token: "more" }, { task_arns: [] }],
                           describe_tasks: { tasks: [{
                             task_arn: task_arn, cluster_arn: cluster, group: "service:shop-web",
                             task_definition_arn: "arn:aws:ecs:us-east-1:111111111111:task-definition/shop-web:3",
                             last_status: "RUNNING", health_status: "HEALTHY", launch_type: "FARGATE",
                             started_at: Time.utc(2026, 12, 1, 5, 10), availability_zone: "us-east-1a",
                             cpu: "256", memory: "512", tags: [{ key: "app", value: "shop" }],
                             attachments: [{ type: "ElasticNetworkInterface",
                                             details: [{ name: "privateIPv4Address", value: "10.0.1.23" }] }]
                           }] }
                         }, region: "us-east-1", credentials: Aws::Credentials.new("a", "b"))
  end
  let(:regions) { [] }

  subject(:tasks) { described_class.new(clients: ->(region) { (regions << region) && client }).collect([cluster]) }

  it "lists running tasks of each cluster, in its region, with what the view needs" do
    expect(tasks.size).to eq(1)
    expect(tasks.first).to include("arn" => task_arn, "resource_type" => "ecs:task", "region" => "us-east-1",
                                   "tags" => { "app" => "shop" })
    expect(tasks.first["details"]).to include("group" => "service:shop-web", "last_status" => "RUNNING",
                                              "started_at" => "2026-12-01T05:10:00Z", "private_ip" => "10.0.1.23")
    expect(regions).to eq(["us-east-1"])
  end

  it "follows every page of task ARNs and asks only for running tasks" do
    tasks
    lists = client.api_requests.select { |r| r[:operation_name] == :list_tasks }
    expect(lists.map { |r| r[:params] }).to eq([{ cluster: cluster, desired_status: "RUNNING" },
                                                { cluster: cluster, desired_status: "RUNNING", next_token: "more" }])
  end

  it "marks only complete clusters, including one whose listed task stopped" do
    collector = described_class.new(clients: ->(_) { client })
    complete = []
    client.stub_responses(:list_tasks, task_arns: [task_arn])
    client.stub_responses(:describe_tasks, [
                            { failures: [{ arn: task_arn, reason: "ACCESS_DENIED" }] },
                            { failures: [{ arn: task_arn, reason: "MISSING" }] }
                          ])
    2.times { expect(collector.collect([cluster]) { |arn| complete << arn }).to eq([]) }
    expect(complete).to eq([cluster])
  end
end
