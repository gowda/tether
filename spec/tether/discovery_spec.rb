# frozen_string_literal: true

RSpec.describe Tether::Discovery do
  let(:path) { File.join(__dir__, "..", "fixtures", "discovery.json") }

  it "reads the account and every resource, with empty tags when none are given" do
    discovery = described_class.read(path)
    expect(discovery.account_id).to eq("111111111111")
    expect(discovery.resources.size).to eq(9)
    expect(discovery.resources.find { |r| r["service"] == "ec2" && r["resource_type"].end_with?("interface") }["tags"])
      .to eq({})
  end

  it "writes what it reads" do
    out = File.join(tmp_dir, "copy.json")
    described_class.read(path).write(out)
    expect(JSON.parse(File.read(out))).to eq(JSON.parse(File.read(path)).tap do |data|
      data["resources"].each { |r| r["tags"] ||= {} }
    end)
  end

  it "refuses another contract" do
    out = File.join(tmp_dir, "old.json")
    File.write(out, JSON.generate("contract" => "other/v0", "resources" => []))
    expect { described_class.read(out) }.to raise_error(Tether::Error, %r{expected tether.discovery/v1})
  end

  it "names a resource that lacks a required field" do
    out = File.join(tmp_dir, "bad.json")
    File.write(out, JSON.generate("contract" => described_class::CONTRACT, "account_id" => "1",
                                  "collected_at" => "now", "resources" => [{ "arn" => "arn:x", "service" => "s3" }]))
    expect { described_class.read(out) }.to raise_error(Tether::Error, /"arn:x" lacks resource_type, region/)
  end
end
