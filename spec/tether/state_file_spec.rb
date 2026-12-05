# frozen_string_literal: true

RSpec.describe Tether::StateFile do
  subject(:entries) { described_class.parse(read_fixture("shop.tfstate")) }

  let(:managed) { entries.select(&:managed?) }

  it "keeps data sources apart from managed resources" do
    expect(entries.reject(&:managed?).map(&:address)).to eq(%w[data.aws_caller_identity.current])
    expect(managed.map(&:type)).to eq(%w[aws_sqs_queue aws_security_group aws_security_group])
  end

  it "keeps the attributes of each instance" do
    expect(managed.first.attributes).to include("arn" => "arn:aws:sqs:us-east-1:111111111111:shop-orders")
  end

  it "builds full addresses with module paths and index keys" do
    expect(managed.map(&:address)).to eq(
      ["aws_sqs_queue.orders", 'module.web.aws_security_group.this["public"]', "module.web.aws_security_group.this[0]"]
    )
  end

  it "reads the id and the ARN of each instance" do
    expect(managed.first.to_h).to include(resource_id: "https://sqs.us-east-1.amazonaws.com/111111111111/shop-orders",
                                          arn: "arn:aws:sqs:us-east-1:111111111111:shop-orders")
    expect(managed.last.arn).to be_nil
  end

  it "keeps AWS and Datadog resources when Datadog tags are a list" do
    monitor = { "mode" => "managed", "type" => "datadog_monitor", "name" => "sample",
                "instances" => [{ "attributes" => { "id" => "123", "tags" => ["env:test"] } }] }
    data = JSON.parse(read_fixture("shop.tfstate"))
    data.fetch("resources") << monitor

    parsed = described_class.parse(data.to_json)
    expect(parsed.map(&:address)).to eq(entries.map(&:address) + ["datadog_monitor.sample"])
    expect(parsed.last.tags).to eq({})
  end

  it "refuses other state versions" do
    expect { described_class.parse('{"version": 3}') }.to raise_error(Tether::Error, /unsupported state version/)
  end
end
