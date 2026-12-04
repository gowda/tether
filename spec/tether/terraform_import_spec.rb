# frozen_string_literal: true

RSpec.describe Tether::TerraformImport do
  subject(:importer) { described_class.new }

  def block(arn, type, tags = {})
    importer.block("arn" => arn, "resource_type" => type, "tags" => tags)
  end

  it "imports a queue by its URL" do
    expect(block("arn:aws:sqs:us-east-1:111111111111:shop-orders", "sqs:queue").to_hcl).to eq(<<~HCL)
      import {
        to = aws_sqs_queue.shop_orders
        id = "https://sqs.us-east-1.amazonaws.com/111111111111/shop-orders"
      }
    HCL
  end

  it "uses the import id that each type expects" do
    {
      ["arn:aws:s3:::shop-exports", "s3:bucket"] => "shop-exports",
      ["arn:aws:sns:us-east-1:1:alerts", "sns:topic"] => "arn:aws:sns:us-east-1:1:alerts",
      ["arn:aws:logs:us-east-1:1:log-group:/ecs/shop-web:*", "logs:log-group"] => "/ecs/shop-web",
      ["arn:aws:ecs:us-east-1:1:service/main/shop-web", "ecs:service"] => "main/shop-web",
      ["arn:aws:ecs:us-east-1:1:service/fixture-service/shop-web", "ecs:service"] => "fixture-service/shop-web",
      ["arn:aws:ecr:us-east-1:1:repository/team/api", "ecr:repository"] => "team/api",
      ["arn:aws:events:us-east-1:1:rule/fixture-bus/route", "events:rule"] => "fixture-bus/route",
      ["arn:aws:iam::1:role/service/shop-task", "iam:role"] => "shop-task",
      ["arn:aws:cloudwatch:us-east-1:1:alarm:shop-5xx", "cloudwatch:alarm"] => "shop-5xx"
    }.each do |(arn, type), id|
      expect(block(arn, type).import_id).to eq(id), arn
    end
  end

  it "names the block from the Name tag and keeps names unique" do
    first = block("arn:aws:ec2:us-east-1:1:security-group/sg-1", "ec2:security-group", "Name" => "Web SG")
    second = block("arn:aws:ec2:us-east-1:1:security-group/sg-2", "ec2:security-group", "Name" => "web sg")
    third = block("arn:aws:ec2:us-east-1:1:security-group/sg-3", "ec2:security-group", "Name" => "Web SG 2")
    expect([first.name, second.name, third.name]).to eq(%w[web_sg web_sg_2 web_sg_2_2])
  end

  it "returns nil for a type it cannot import yet" do
    expect(block("arn:aws:apigateway:us-east-1::/restapis/abc", "apigateway:restapis")).to be_nil
  end
end
