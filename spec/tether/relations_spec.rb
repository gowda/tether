# frozen_string_literal: true

RSpec.describe Tether::Relations do
  let(:at) { "us-east-1:111111111111" }

  def row(type, arn, details = {})
    { "arn" => arn, "resource_type" => type, "region" => "us-east-1", "details" => details }
  end

  let(:service) { "arn:aws:ecs:#{at}:service/shop/shop-api" }
  let(:worker) { "arn:aws:ecs:#{at}:service/shop/shop-worker" }
  let(:definition) { "arn:aws:ecs:#{at}:task-definition/shop-api:7" }
  let(:registry) { "arn:aws:servicediscovery:#{at}:service/srv-api" }
  let(:log_group) { "arn:aws:logs:#{at}:log-group:/ecs/shop-api" }
  let(:target_group) { "arn:aws:elasticloadbalancing:#{at}:targetgroup/shop-api/9" }
  let(:load_balancer) { "arn:aws:elasticloadbalancing:#{at}:loadbalancer/app/shop/1" }
  let(:listener) { "arn:aws:elasticloadbalancing:#{at}:listener/app/shop/1/2" }
  let(:rule) { "arn:aws:elasticloadbalancing:#{at}:listener-rule/app/shop/1/2/3" }
  let(:api_group) { "arn:aws:ec2:#{at}:security-group/sg-api" }
  let(:shared_group) { "arn:aws:ec2:#{at}:security-group/sg-shared" }
  let(:db_group) { "arn:aws:ec2:#{at}:security-group/sg-db" }
  let(:database) { "arn:aws:rds:#{at}:db:shop" }
  let(:function) { "arn:aws:lambda:#{at}:function:shop-mailer" }
  let(:queue) { "arn:aws:sqs:#{at}:shop-mail" }
  let(:dead_letters) { "arn:aws:sqs:#{at}:shop-mail-dlq" }
  let(:alarm) { "arn:aws:cloudwatch:#{at}:alarm:shop-api-cpu" }
  let(:interface) { "arn:aws:ec2:#{at}:network-interface/eni-1" }

  let(:rows) do
    [
      row("ecs:service", service, "task_definition" => "shop-api:7", "registries" => [registry],
                                  "target_groups" => [target_group], "security_groups" => %w[sg-api sg-shared]),
      row("ecs:service", worker, "task_definition" => "shop-worker:3", "security_groups" => %w[sg-shared]),
      row("ecs:task-definition", definition), row("servicediscovery:service", registry),
      row("logs:log-group", log_group),
      row("elasticloadbalancing:targetgroup", target_group, "load_balancers" => [load_balancer]),
      row("elasticloadbalancing:loadbalancer/app", load_balancer), row("elasticloadbalancing:listener/app", listener),
      row("elasticloadbalancing:listener-rule/app", rule, "hosts" => ["api.shop.example"], "paths" => [],
                                                          "forward_to" => target_group),
      row("ec2:security-group", api_group), row("ec2:security-group", shared_group),
      row("ec2:security-group", db_group, "ingress" => [{ "sources" => %w[sg-api] }]),
      row("rds:db", database, "security_groups" => %w[sg-db]),
      row("lambda:function", function, "event_sources" => [queue]),
      row("sqs:queue", queue, "dead_letter_queue" => dead_letters), row("sqs:queue", dead_letters),
      row("cloudwatch:alarm", alarm, "dimensions" => { "ClusterName" => "shop", "ServiceName" => "shop-api" }),
      row("ec2:network-interface", interface, "description" => "ELB app/shop/1")
    ]
  end

  subject(:relations) { described_class.new(rows) }

  it "gives an ECS service its task definition, Cloud Map service, log group, target group and alarms" do
    expect(relations.owned(service)).to contain_exactly(definition, registry, log_group, target_group, api_group, alarm)
    expect(relations.root(definition)).to eq(service)
  end

  it "keeps a shared task family for both services in the same AWS location only" do
    rows.find { |resource| resource["arn"] == worker }["details"]["task_definition"] = "shop-api:7"
    other_locations = [
      definition.sub("111111111111", "222222222222"),
      definition.sub("us-east-1", "us-west-2"),
      definition.sub("arn:aws:", "arn:aws-us-gov:")
    ]
    rows.concat(other_locations.map { |arn| row("ecs:task-definition", arn) })

    expect(relations.used_by(definition)).to contain_exactly(service, worker)
    other_locations.each { |arn| expect(relations.used_by(arn)).to be_empty }
    expect(other_locations & relations.owned(service)).to be_empty
  end

  it "makes a security group that several services run in a shared dependency" do
    expect(relations.owner_of(shared_group)).to be_nil
    expect(relations.used_by(shared_group)).to contain_exactly(service, worker)
  end

  it "puts listeners and rules under their load balancer" do
    expect(relations.owners(rule)).to eq([listener, load_balancer])
    expect(relations.owner_of(interface)).to eq(load_balancer)
  end

  it "connects a load balancer to the service its target group leads to, with the route" do
    connection = relations.traffic_in(service).first
    expect([connection.from, connection.note]).to eq([load_balancer, "api.shop.example"])
  end

  it "lets the services a database's security group admits use the database" do
    expect(relations.used_by(database)).to eq([service])
    expect(relations.owner_of(db_group)).to eq(database)
  end

  it "connects a queue to the function it triggers, and gives the queue its dead-letter queue" do
    expect(relations.traffic_out(queue).map(&:to)).to eq([function])
    expect(relations.owner_of(dead_letters)).to eq(queue)
  end

  it "lists every part a resource owns, through its parts" do
    expect(relations.parts(load_balancer)).to contain_exactly(listener, rule, interface)
  end
end
