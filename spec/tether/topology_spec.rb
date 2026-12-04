# frozen_string_literal: true

RSpec.describe Tether::Topology do
  subject(:topology) { described_class.new(rows, owners: { "sg-web" => "network/infra", topic => "orders/infra" }) }

  let(:topic) { "arn:aws:sns:us-east-1:111111111111:orders-events" }
  let(:rows) do
    Tether::StateFile.parse(read_fixture("flow.tfstate")).map do |entry|
      { "repository" => "shop", "environment" => "develop", "address" => entry.address, "type" => entry.type,
        "mode" => entry.mode, "attributes" => entry.attributes, "tags" => entry.tags }
    end
  end

  def section(title)
    topology.sections.find { |s| s.title == title }
  end

  def path(node, *labels)
    labels.reduce(node) do |current, label|
      current.children.find { |edge| edge.label == label }&.node or raise "no #{label} under #{current.key}"
    end
  end

  it "starts ingress at the shared load balancer and follows traffic to the service" do
    lb = section("Ingress").roots.first
    expect(topology.kind(lb)).to eq("Load balancer")
    service = path(lb, "listener", "forwards to", "sends traffic to")
    expect(topology.name(service)).to eq("shop-web")
    expect(topology.name(path(service, "security group"))).to eq("allow-http")
    expect(path(service, "security group").owner).to eq("network/infra")
  end

  it "folds forwarding rules into routes on the target group and keeps redirects on the listener" do
    listener = path(section("Ingress").roots.first, "listener")
    group = path(listener, "forwards to")
    expect(group.routes.map { |rule| topology.route(rule) }).to eq(["shop.example.com /api/*"])
    redirect = path(listener, "rule")
    expect(topology.details(redirect)).to include("redirects to shop.example.com (HTTP_301)")
  end

  it "lists only the shared group's routes for the current listener and includes default forwarding" do
    listener = path(section("Ingress").roots.first, "listener")
    group = path(listener, "forwards to")
    listener.attributes["default_action"] = [{ "type" => "forward", "target_group_arn" => group.arn }]
    rule = group.routes.first
    unrelated = rule.dup
    unrelated.attributes = rule.attributes.merge("listener_arn" => "arn:other-listener")
    group.routes << unrelated

    expect(topology.listener_rules(listener)).to include([rule, group], [nil, group])
    expect(topology.listener_rules(listener)).not_to include([unrelated, group])
  end

  it "hangs the task definition, its roles, logs and autoscaling under the service" do
    service = path(section("Ingress").roots.first, "listener", "forwards to", "sends traffic to")
    task = path(service, "runs")
    expect(path(task, "task role", "inline policy").address).to eq("aws_iam_role_policy.queues")
    expect(path(task, "logs").address).to eq("module.web.aws_cloudwatch_log_group.web")
    expect(path(service, "autoscaling").address).to eq("aws_appautoscaling_target.web")
  end

  it "starts messaging at a topic another repository owns and follows it to the dead-letter queue" do
    root = section("Events and messaging").roots.first
    expect([root.placeholder, root.owner]).to eq([true, "orders/infra"])
    queue = path(root, "subscription", "delivers to")
    expect(topology.grants(queue)).to eq(["role shop-task may sqs:ReceiveMessage"])
    expect(path(queue, "dead-letter queue").address).to eq("aws_sqs_queue.orders_dlq")
  end

  it "reads a data source once however many modules declare it, and drops ones that lead nowhere" do
    expect(topology.nodes.count { |node| node.type == "aws_lb" }).to eq(1)
    expect(topology.nodes.map(&:type)).to include("aws_caller_identity")
    expect(topology.sections.flat_map(&:roots).map(&:type)).not_to include("aws_caller_identity")
  end

  it "drops the repository and environment from names, and keeps hosts whole" do
    names = topology.nodes.select(&:managed?).to_h { |node| [node.address, topology.short_name(node)] }
    expect(names).to include("aws_ecs_service.web" => "web", "aws_sqs_queue.orders_dlq" => "orders-dlq",
                             "module.web.aws_cloudwatch_log_group.web" => "/ecs/web",
                             "aws_sns_topic_subscription.orders" => "sqs orders",
                             "aws_lb_listener_rule.old_host" => "old.example.com")
  end

  it "separates identical ECS names by account and region and distinguishes zero tasks from no discovery" do
    scopes = %w[us-east-1:111111111111 us-east-1:222222222222 us-west-2:111111111111 us-east-1:333333333333]
    services = scopes.map do |scope|
      { "type" => "aws_ecs_service", "address" => scope,
        "attributes" => { "arn" => "arn:aws:ecs:#{scope}:service/main/shop-web", "name" => "shop-web" } }
    end
    tasks = scopes.first(3).map do |scope|
      { "arn" => "arn:aws:ecs:#{scope}:task/main/fixture",
        "details" => { "group" => "service:shop-web", "cluster_arn" => "arn:aws:ecs:#{scope}:cluster/main" } }
    end
    sampled_clusters = tasks.map { |task| task.dig("details", "cluster_arn") }
    nonrunning = %w[PENDING STOPPED].map do |status|
      tasks.first.merge("details" => tasks.first["details"].merge("last_status" => status))
    end
    topology = described_class.new(services, tasks: tasks + nonrunning, sampled_clusters: sampled_clusters)
    expect(topology.nodes.map { |node| topology.tasks(node) }).to eq(tasks.map { |task| [task] } + [[]])
    expect(topology.nodes.map { |node| topology.tasks_loaded?(node) }).to eq([true, true, true, false])

    without_tasks = described_class.new(services, sampled_clusters: ["arn:aws:ecs:us-east-1:111111111111:cluster/main"])
    expect(without_tasks.tasks_loaded?(without_tasks.nodes.first)).to be(true)
    expect(without_tasks.tasks(without_tasks.nodes.first)).to be_empty
    expect(without_tasks.tasks_loaded?(without_tasks.nodes[2])).to be(false)
  end

  it "puts what nothing leads to under Other and counts every managed resource once" do
    expect(section("Other").roots.map(&:address)).to eq(["aws_iam_service_linked_role.x"])
    seen = {}
    total = topology.sections.sum { |s| s.roots.sum { |root| topology.resource_count(root, seen) } }
    expect(total).to eq(rows.count { |row| row["mode"] == "managed" })
  end
end
