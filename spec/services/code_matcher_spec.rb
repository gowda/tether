# frozen_string_literal: true

require "rails_helper"

RSpec.describe CodeMatcher do
  def resource(arn, type, tags = {})
    { "arn" => arn, "resource_type" => type, "tags" => tags }
  end

  let(:inventory) do
    [resource("arn:aws:sqs:us-east-1:111111111111:shop-orders", "sqs:queue"),
     resource("arn:aws:s3:::uat-shop-assets", "s3:bucket", "environment" => "uat"),
     resource("arn:aws:s3:::prod-shop-assets", "s3:bucket", "environment" => "production"),
     resource("arn:aws:iam::111111111111:role/shop-a", "iam:role"),
     resource("arn:aws:iam::111111111111:role/shop-b", "iam:role"),
     resource("arn:aws:sns:us-east-1:111111111111:shop-events-a", "sns:topic", "environment" => "uat"),
     resource("arn:aws:sns:us-east-1:111111111111:shop-events-b", "sns:topic", "environment" => "uat"),
     *(1..3).map do |n|
       resource("arn:aws:ecs:us-east-1:111111111111:task-definition/shop-web-uat:#{n}", "ecs:task-definition",
                "environment" => "uat")
     end,
     resource("arn:aws:ecs:us-east-1:111111111111:task-definition/shop-web-production:1", "ecs:task-definition",
              "environment" => "production")]
  end

  let(:blocks) do
    Tether::TerraformCode.blocks("main.tf" => <<~HCL)
      resource "aws_sqs_queue" "orders" { name = "shop-orders" }
      resource "aws_s3_bucket" "assets" { bucket = "${var.environment}-shop-assets" }
      resource "aws_iam_role" "workers" {
        for_each = toset(["a", "b"])
        name     = "shop-${each.key}"
      }
      resource "aws_sns_topic" "unknown" { name = "nowhere" }
      resource "aws_sns_topic" "events" { name = "shop-events-${var.key}" }
      resource "aws_ecs_task_definition" "web" { family = "shop-web-${var.environment}" }
    HCL
  end

  def levels(environment, state_rows: [])
    matcher = described_class.new(repository: "shop", environment: environment, inventory: inventory,
                                  state_rows: state_rows)
    matcher.match(blocks).to_h { |m| [m.block.address, [m.level, m.arns.size, m.candidates.size]] }
  end

  it "matches by name, narrows by the environment tag, and leaves repeated blocks ambiguous" do
    expect(levels("uat")).to eq("aws_sqs_queue.orders" => ["matched", 1, 1],
                                "aws_s3_bucket.assets" => ["matched", 1, 1],
                                "aws_iam_role.workers" => ["ambiguous", 0, 2],
                                "aws_sns_topic.events" => ["ambiguous", 0, 2],
                                "aws_ecs_task_definition.web" => ["matched", 3, 3])
  end

  it "matches one resource per environment when one branch serves every environment" do
    expect(levels("")["aws_s3_bucket.assets"]).to eq(["matched", 2, 2])
  end

  it "leaves a block ambiguous when several resources of one environment fit" do
    expect(levels("")["aws_sns_topic.events"]).to eq(["ambiguous", 0, 2])
  end

  it "matches a task definition to every revision of its family" do
    expect(levels("uat")["aws_ecs_task_definition.web"]).to eq(["matched", 3, 3])
    expect(levels("")["aws_ecs_task_definition.web"]).to eq(["matched", 4, 4])
  end

  it "takes the resources that a state names as confirmed" do
    rows = %w[a b].map do |key|
      { "repository" => "shop", "environment" => "uat", "block_address" => "aws_iam_role.workers",
        "arn" => "arn:aws:iam::111111111111:role/shop-#{key}" }
    end
    expect(levels("uat", state_rows: rows)["aws_iam_role.workers"]).to eq(["confirmed", 2, 2])
  end
end
