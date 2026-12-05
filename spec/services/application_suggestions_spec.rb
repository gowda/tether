# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApplicationSuggestions do
  let(:project) { create_tenant[2] }
  let(:project_context) { ProjectContext.new(project) }

  def inventory(*rows)
    IndexStore.new(project).replace_inventory("develop", rows.map do |row|
      { service: row[:arn].split(":")[2], resource_type: "x", region: "us-east-1", tags: {}, details: {} }.merge(row)
    end)
  end

  it "groups a load balancer with the target groups and services behind it" do
    lb = "arn:aws:elasticloadbalancing:us-east-1:111111111111:loadbalancer/app/shop-alb/1"
    tg = "arn:aws:elasticloadbalancing:us-east-1:111111111111:targetgroup/shop-web/2"
    service = "arn:aws:ecs:us-east-1:111111111111:service/main/shop-web"
    inventory({ arn: lb, details: { "target_groups" => [tg], "listeners" => [], "services" => [service],
                                    "task_definitions" => [] } }, { arn: tg }, { arn: service })
    suggestion = described_class.new(project_context).list.first
    expect(suggestion.name).to eq("shop")
    expect(suggestion.items.map(&:arn)).to contain_exactly(lb, tg, service)
  end

  it "suggests applications from managed_by and application tags" do
    inventory({ arn: "arn:aws:sqs:us-east-1:111111111111:a", tags: { "managed_by" => "auth-service/infra" } },
              { arn: "arn:aws:sqs:us-east-1:111111111111:b", tags: { "application" => "billing" } })
    expect(described_class.new(project_context).list.map(&:name)).to contain_exactly("auth-service", "billing")
  end

  it "suggests an application from three or more names that share a prefix" do
    inventory(*%w[orders-queue orders-dlq orders_events].map { |n| { arn: "arn:aws:sqs:us-east-1:111111111111:#{n}" } })
    suggestion = described_class.new(project_context).list.first
    expect([suggestion.name, suggestion.items.size]).to eq(["orders", 3])
    expect(Tether::Categories.new("categories" => { "orders" => [{ "arn" => suggestion.rule[:arns].first }] })
             .category_for("arn" => "arn:aws:sqs:us-east-1:111111111111:orders-queue", "tags" => {})).to eq("orders")
  end
end
