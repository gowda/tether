# frozen_string_literal: true

require "aws-sdk-s3"

RSpec.describe Tether::Collectors::State do
  let(:config) { Tether::Config.new(config_data) }
  let(:store) { Tether::Store.new(config.database) }
  let(:s3) do
    Aws::S3::Client.new(stub_responses: {
                          list_objects_v2: { contents: [{ key: "shop.tfstate" }, { key: "uat/shop.tfstate" },
                                                        { key: "notes.txt" }, { key: "broken.tfstate" }] },
                          get_object: lambda { |context|
                            body = context.params[:key] == "broken.tfstate" ? "{" : read_fixture("shop.tfstate")
                            { body: body }
                          }
                        }, region: "us-east-1", credentials: Aws::Credentials.new("a", "b"))
  end

  subject(:result) do
    described_class.new(config: config, store: store, s3_client: s3).collect(config.account("develop"))
  end

  it "stores every managed instance of every state file" do
    expect(result.state_files).to eq(2)
    expect(result.resources).to eq(6)
  end

  it "reports a state file it cannot parse" do
    expect(result.skipped).to contain_exactly(a_string_starting_with("broken.tfstate"))
  end

  it "assigns the environment from the state key" do
    result
    expect(store.environments("shop")).to eq(%w[develop uat])
  end

  it "maps an ARN to its address" do
    result
    owners = store.owners("arn:aws:sqs:us-east-1:111111111111:shop-orders")
    expect(owners.map { |o| [o["environment"], o["address"]] })
      .to contain_exactly(%w[develop aws_sqs_queue.orders], %w[uat aws_sqs_queue.orders])
  end

  it "lists the state files whose environment nothing names, and loads the rest" do
    config = Tether::Config.new(config_data.tap { |data| data["accounts"]["develop"]["environment"] = nil })
    result = described_class.new(config: config, store: Tether::Store.new(config.database), s3_client: s3)
                            .collect(config.account("develop"))

    expect(result.without_environment).to contain_exactly("shop.tfstate", "broken.tfstate")
    expect(result.state_files).to eq(1)
  end

  it "drops state files that left the bucket" do
    store.replace_state("develop", "gone.tfstate",
                        [{ repository: "gone", environment: "develop", address: "aws_s3_bucket.x",
                           type: "aws_s3_bucket" }])
    result
    expect(store.resources("gone")).to be_empty
  end
end
