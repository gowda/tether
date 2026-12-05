# frozen_string_literal: true

require "spec_helper"

RSpec.describe Tether::Describer do
  def describe_resource(type, arn, details = {}, tags = {})
    described_class.new.describe(resource_type: type, arn: arn, details: details, tags: tags)
  end

  it "names a Cloud Map service by its DNS name and the ECS service behind it" do
    d = describe_resource("servicediscovery:service", "arn:aws:servicediscovery:us-east-1:111111111111:service/srv-abc",
                          "dns_name" => "api.shop.local", "namespace_type" => "DNS_PRIVATE", "service" => "shop-api")
    expect(d.to_h).to eq(title: "api.shop.local", kind: "AWS Cloud Map · Service", summary: "private DNS · → shop-api",
                         related: {})
  end

  it "names a DNS zone by its domain" do
    d = describe_resource("route53:hostedzone", "arn:aws:route53:::hostedzone/Z1",
                          "domain" => "shop.example", "private" => false, "records" => 42)
    expect([d.title, d.summary]).to eq(["shop.example", "public · 42 records"])
  end

  it "says what a routing rule matches and where it sends traffic" do
    d = describe_resource("elasticloadbalancing:listener-rule/app",
                          "arn:aws:elasticloadbalancing:us-east-1:111111111111:listener-rule/app/shop/1/2/3",
                          "hosts" => ["api.shop.example"], "paths" => ["/v1/*"], "priority" => "10",
                          "forward_to" => "arn:aws:elasticloadbalancing:us-east-1:111111111111:targetgroup/shop-api/9")
    expect([d.title, d.summary]).to eq(["api.shop.example · /v1/*", "→ shop-api · on shop · priority 10"])
  end

  it "reads a parameter's path and a queue's dead-letter queue" do
    parameter = describe_resource("ssm:parameter", "arn:aws:ssm:us-east-1:111111111111:parameter/shop/develop/API_KEY")
    expect([parameter.title, parameter.summary]).to eq(["API_KEY", "/shop/develop/API_KEY"])

    queue = describe_resource("sqs:queue", "arn:aws:sqs:us-east-1:111111111111:shop-orders",
                              "dead_letter_queue" => "arn:aws:sqs:us-east-1:111111111111:shop-orders-dlq",
                              "retention_days" => 4)
    expect(queue.summary).to eq("dead letters go to shop-orders-dlq · keeps messages 4 days")
  end

  it "links an ECS service to its task definition and security groups" do
    group = { "id" => "sg-1", "name" => "shop-api-tasks",
              "arn" => "arn:aws:ec2:us-east-1:111111111111:security-group/sg-1" }
    d = describe_resource("ecs:service", "arn:aws:ecs:us-east-1:111111111111:service/shop/shop-api",
                          "desired" => 2, "running" => 2, "cluster" => "shop", "task_definition" => "shop-api:7",
                          "task_definition_arn" => "arn:aws:ecs:us-east-1:111111111111:task-definition/shop-api:7",
                          "security_group_refs" => [group])
    expect(d.summary).to eq("2 of 2 running · in shop")
    expect(d.related).to eq(
      "Task definition" => [["shop-api:7", "arn:aws:ecs:us-east-1:111111111111:task-definition/shop-api:7"]],
      "Security group" => [["shop-api-tasks", "arn:aws:ec2:us-east-1:111111111111:security-group/sg-1"]]
    )
  end

  it "names the service and resource type as AWS does" do
    d = describe_resource("elasticloadbalancing:loadbalancer/app",
                          "arn:aws:elasticloadbalancing:us-east-1:111111111111:loadbalancer/app/shop/1")
    expect(d.kind).to eq("Elastic Load Balancing · Application Load Balancer")
  end

  it "falls back to the name and the AWS type for a type it does not know" do
    d = describe_resource("example:widget", "arn:aws:example:us-east-1:111111111111:widget/w-1", {}, "Name" => "Widget")
    expect(d.to_h).to eq(title: "Widget", kind: "example · Widget", summary: nil, related: {})
  end
end
