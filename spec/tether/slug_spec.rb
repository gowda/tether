# frozen_string_literal: true

RSpec.describe Tether::Slug do
  it "makes lowercase words from the service and resource of an ARN, then a short digest" do
    expect(described_class.for("arn:aws:ecs:us-east-1:111111111111:task-definition/shop-web:3"))
      .to match(/\Aecs-task-definition-shop-web-3-[0-9a-f]{6}\z/)
  end

  it "keeps the same name in two accounts apart" do
    a = described_class.for("arn:aws:sqs:us-east-1:111111111111:shop-orders")
    b = described_class.for("arn:aws:sqs:us-east-1:222222222222:shop-orders")
    expect(a).not_to eq(b)
    expect(a).to eq(described_class.for("arn:aws:sqs:us-east-1:111111111111:shop-orders"))
  end

  it "uses the id of a resource that has no ARN" do
    expect(described_class.for("sg-0def")).to match(/\Asg-0def-[0-9a-f]{6}\z/)
  end
end
