# frozen_string_literal: true

require "spec_helper"
require "aws-sdk-ecs"
require "aws-sdk-servicediscovery"
require "aws-sdk-sqs"

require "aws-sdk-ec2"

RSpec.describe Tether::Collectors::ResourceFacts do
  let(:cluster) { "arn:aws:ecs:us-east-1:111111111111:cluster/shop" }
  let(:service) { "arn:aws:ecs:us-east-1:111111111111:service/shop/shop-api" }
  let(:registry) { "arn:aws:servicediscovery:us-east-1:111111111111:service/srv-1" }
  let(:queue) { "arn:aws:sqs:us-east-1:111111111111:shop-orders" }
  let(:resources) do
    [{ "arn" => cluster, "resource_type" => "ecs:cluster", "region" => "us-east-1" },
     { "arn" => service, "resource_type" => "ecs:service", "region" => "us-east-1" },
     { "arn" => registry, "resource_type" => "servicediscovery:service", "region" => "us-east-1" },
     { "arn" => queue, "resource_type" => "sqs:queue", "region" => "us-east-1" }]
  end

  let(:clients) do
    ecs_service = { service_arn: service, service_name: "shop-api", desired_count: 2, running_count: 2,
                    launch_type: "FARGATE",
                    task_definition: "arn:aws:ecs:us-east-1:111111111111:task-definition/shop-api:7",
                    service_registries: [{ registry_arn: registry }], load_balancers: [] }
    ecs = Aws::ECS::Client.new(stub_responses: { list_services: { service_arns: [service] },
                                                 describe_services: { services: [ecs_service] } })
    discovery = { list_namespaces: { namespaces: [{ id: "ns-1", name: "shop.local", type: "DNS_PRIVATE" }] },
                  list_services: { services: [{ id: "srv-1", arn: registry, name: "api" }] },
                  get_service: { service: { id: "srv-1", namespace_id: "ns-1" } } }
    sd = Aws::ServiceDiscovery::Client.new(stub_responses: discovery)
    redrive = { deadLetterTargetArn: "#{queue}-dlq", maxReceiveCount: 5 }.to_json
    attributes = { "MessageRetentionPeriod" => "345600", "RedrivePolicy" => redrive }
    sqs = Aws::SQS::Client.new(stub_responses: { get_queue_attributes: { attributes: attributes } })
    { ecs: ecs, servicediscovery: sd, sqs: sqs }
  end

  let(:details) do
    described_class.new(clients: ->(service, _region) { clients.fetch(service) }).annotate(resources)
                   .to_h { |r| [r["arn"], r["details"]] }
  end

  it "records what an ECS service runs, and links its discovery name to it" do
    expect(details[service]).to include("desired" => 2, "running" => 2, "task_definition" => "shop-api:7",
                                        "cluster" => "shop")
    expect(details[registry]).to include("dns_name" => "api.shop.local", "service" => "shop-api")
  end

  it "records where a queue's failed messages go" do
    expect(details[queue]).to include("dead_letter_queue" => "#{queue}-dlq", "max_receives" => 5,
                                      "retention_days" => 4)
  end

  it "records IPv6 ranges alongside IPv4 sources in security group permissions" do
    arn = "arn:aws:ec2:us-east-1:111111111111:security-group/sg-fixture"
    client = Aws::EC2::Client.new(region: "us-east-1", stub_responses: true)
    client.stub_responses(:describe_security_groups, security_groups: [
                            { owner_id: "111111111111", group_id: "sg-fixture", group_name: "fixture",
                              ip_permissions: [{ ip_protocol: "tcp", from_port: 443, to_port: 443,
                                                 ip_ranges: [{ cidr_ip: "192.0.2.0/24" }],
                                                 ipv_6_ranges: [{ cidr_ipv_6: "2001:db8::/32" }] }] } # rubocop:disable Naming/VariableNumber
                          ])
    resource = { "arn" => arn, "resource_type" => "ec2:security-group", "region" => "us-east-1" }
    described_class.new(clients: ->(_service, _region) { client }).annotate([resource])
    expect(resource.dig("details", "ingress").first["sources"]).to eq(["192.0.2.0/24", "2001:db8::/32"])
  end
end
