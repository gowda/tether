# frozen_string_literal: true

RSpec.describe Tether::Categories do
  subject(:categories) do
    described_class.new("categories" => {
                          "cache" => [{ "tags" => { "managed_by" => "cache/infra" } }],
                          "exports" => [{ "arn" => "arn:aws:s3:::shop-exports-*" }],
                          "alarms" => [{ "resource_type" => "cloudwatch:alarm", "tags" => { "team" => "*" } }]
                        })
  end

  def resource(arn, type = "s3:bucket", tags = {})
    { "arn" => arn, "resource_type" => type, "tags" => tags }
  end

  it "matches by tag" do
    expect(categories.category_for(resource("arn:aws:sns:x", "sns:topic",
                                            "managed_by" => "cache/infra"))).to eq("cache")
  end

  it "matches by ARN glob" do
    expect(categories.category_for(resource("arn:aws:s3:::shop-exports-old"))).to eq("exports")
  end

  it "needs every key of a rule to match, with * for any tag value" do
    expect(categories.category_for(resource("arn:a", "cloudwatch:alarm", "team" => "ops"))).to eq("alarms")
    expect(categories.category_for(resource("arn:a", "cloudwatch:alarm"))).to be_nil
  end

  it "refuses a rule that would match everything" do
    expect { described_class.new("categories" => { "all" => [{}] }) }.to raise_error(Tether::Error, /no tags/)
  end

  it "has no rules without a file" do
    expect(described_class.load(File.join(tmp_dir, "missing.yml")).rules).to be_empty
  end
end
