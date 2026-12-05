# frozen_string_literal: true

require "aws-sdk-resourceexplorer2"

RSpec.describe Tether::Collectors::Discover do
  let(:client) do
    client = Aws::ResourceExplorer2::Client.new(stub_responses: true, region: "us-east-1",
                                                credentials: Aws::Credentials.new("a", "b"))
    client.stub_responses(:list_resources, [
                            { resources: [{ arn: "arn:aws:sqs:us-east-1:111111111111:shop-orders", service: "sqs",
                                            resource_type: "sqs:queue", region: "us-east-1",
                                            properties: [{ name: "tags",
                                                           data: [{ "Key" => "app", "Value" => "shop" }] }] }],
                              next_token: "page-2" },
                            { resources: [{ arn: "arn:aws:ec2:eu-west-1:111111111111:vpc/vpc-1", service: "ec2",
                                            resource_type: "ec2:vpc", region: "eu-west-1", properties: [] }] }
                          ])
    client
  end
  let(:lines) { [] }
  let(:caller_account) { "111111111111" }
  let(:sts) do
    Aws::STS::Client.new(stub_responses: {
                           get_caller_identity: { account: caller_account,
                                                  arn: "arn:aws:sts::#{caller_account}:assumed-role/ro/me" }
                         }, region: "us-east-1", credentials: Aws::Credentials.new("a", "b"))
  end

  subject(:discovery) do
    described_class.new(client: client, sts: sts, account_id: "111111111111",
                        progress: ->(line) { lines << line }).collect
  end

  it "follows every page into one discovery with tags" do
    expect(discovery.account_id).to eq("111111111111")
    expect(discovery.resources.map { |r| [r["resource_type"], r["tags"]] })
      .to eq([["sqs:queue", { "app" => "shop" }], ["ec2:vpc", {}]])
  end

  it "reports progress per page and a summary by service" do
    discovery
    expect(lines).to eq(["credentials: arn:aws:sts::111111111111:assumed-role/ro/me",
                         "page 1: 1 resources, 1 so far", "page 2: 1 resources, 2 so far",
                         "2 resources in 2 regions", "  ec2                      1", "  sqs                      1"])
  end

  it "records an ECS sample on the cluster even when it has no running tasks" do
    arn = "arn:aws:ecs:us-east-1:111111111111:cluster/fixture"
    client.stub_responses(:list_resources, resources: [
                            { arn: arn, service: "ecs", resource_type: "ecs:cluster", region: "us-east-1" }
                          ])
    tasks = instance_double(Tether::Collectors::EcsTasks)
    expect(tasks).to receive(:collect).with([arn]).and_yield(arn).and_return([])

    result = described_class.new(client: client, sts: sts, account_id: "111111111111", ecs_tasks: tasks).collect
    expect(result.resources.fetch(0)).to include("details" => { "tasks_listed" => true })
  end

  context "when the credentials belong to another account" do
    let(:caller_account) { "222222222222" }

    it "stops before listing anything" do
      expect do
        discovery
      end.to raise_error(Tether::Error, /credentials are for account 222222222222.*expected 111111111111/)
      expect(client.api_requests).to be_empty
    end
  end
end
