# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Application flows" do
  let(:tenant) { create_tenant }
  let(:project) { tenant.last }

  before { sign_in_to(tenant[0], tenant[1]) }

  it "links a categorized service through just its target group on a shared balancer" do
    account = project.aws_accounts.create!(name: "Dev", account_id: "111111111111")
    project.set_setting(ProjectContext::CATEGORIES_KEY, "categories:\n  Checkout:\n    - tags: { application: shop }")
    lb = "arn:aws:elasticloadbalancing:us-east-1:111111111111:loadbalancer/app/shop-alb/a"
    group = "arn:aws:elasticloadbalancing:us-east-1:111111111111:targetgroup/shop-target/b"
    other_group = "arn:aws:elasticloadbalancing:us-east-1:111111111111:targetgroup/other-target/c"
    service = "arn:aws:ecs:us-east-1:111111111111:service/main/shop-web"
    rows = [
      { arn: lb, resource_type: "elasticloadbalancing:loadbalancer", service: "elasticloadbalancing",
        details: { "target_groups" => [group, other_group], "services" => [service],
                   "target_group_services" => { group => [service], other_group => [] } } },
      { arn: service, resource_type: "ecs:service", service: "ecs", tags: { "application" => "shop" } }
    ]
    IndexStore.new(project).replace_inventory(account.slug, rows)

    get application_path("Checkout")
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("How a request reaches Checkout", "shop-web", "shop-target")
    expect(response.body).not_to include("other-target", "Services without a load balancer")
    page = response.parsed_body
    expect(page.at_css("#connect_title").text).to include("Checkout")
    expect(page.at_css('section[aria-labelledby="discovered-resources"]').text).to include("shop-web")
    tracked = page.css(".stat").find { |element| element.text.include?("tracked by code") }
    expect(tracked.at_css("b").text).to eq("0")
  end

  it "uses service-side target group membership when a balancer read is incomplete" do
    account = project.aws_accounts.create!(name: "Fixture", account_id: "111111111111")
    elb = "arn:aws:elasticloadbalancing:us-east-1:111111111111"
    balancer = "#{elb}:loadbalancer/app/fixture/a"
    group = "#{elb}:targetgroup/fixture/b"
    service = "arn:aws:ecs:us-east-1:111111111111:service/main/partial-service"
    project.set_setting(ProjectContext::CATEGORIES_KEY, "categories:\n  Fixture:\n    - arn: #{service}")
    rows = [
      { arn: balancer, service: "elasticloadbalancing", resource_type: "elasticloadbalancing:loadbalancer",
        details: { "target_group_services" => { group => [] } } },
      { arn: service, service: "ecs", resource_type: "ecs:service", details: { "target_groups" => [group] } }
    ]
    IndexStore.new(project).replace_inventory(account.slug, rows)

    get application_path("Fixture")
    expect(response.body).to include("partial-service")
    expect(response.body).not_to include("Services without a load balancer")
  end

  it "follows the balancer's target groups and services when only the balancer is categorized" do
    account = project.aws_accounts.create!(name: "Dev", account_id: "111111111111")
    project.set_setting(ProjectContext::CATEGORIES_KEY, "categories:\n  Checkout:\n    - tags: { application: shop }")
    prefix = "arn:aws:elasticloadbalancing:us-east-1:111111111111:"
    group = "#{prefix}targetgroup/shop-target/b"
    service = "arn:aws:ecs:us-east-1:111111111111:service/main/shop-web"
    rows = [
      { arn: "#{prefix}loadbalancer/app/shop-alb/a", resource_type: "elasticloadbalancing:loadbalancer",
        service: "elasticloadbalancing", tags: { "application" => "shop" },
        details: { "target_groups" => [group], "services" => [service] } }
    ]
    IndexStore.new(project).replace_inventory(account.slug, rows)

    get application_path("Checkout")
    expect(response.body).to include("How a request reaches Checkout", "shop-target", "shop-web")
    expect(response.body).not_to include("Services without a load balancer")
  end

  it "uses the linked repository and selected environment for state topology and drift" do
    load_shop(project)
    repository = project.repositories.sole
    project.application_repositories.create!(application: "Checkout", repository: repository)
    %w[develop production].each do |env|
      DriftFinding.create!(project: project, repository: repository.name, environment: env,
                           address: "aws_sqs_queue.#{env}", tf_type: "aws_sqs_queue", first_seen_at: Time.current)
    end
    account = project.aws_accounts.sole
    worker = "arn:aws:ecs:us-east-1:111111111111:service/main/fixture-worker"
    project.set_setting(ProjectContext::CATEGORIES_KEY, "categories:\n  Checkout:\n    - arn: #{worker}")
    inventory = IndexStore.new(project).inventory
    inventory << { "arn" => worker, "resource_type" => "ecs:service", "service" => "ecs", "tags" => {} }
    IndexStore.new(project).replace_inventory(account.slug, inventory.map(&:symbolize_keys))
    second = project.repositories.create!(name: "billing", local_path: "/tmp/fixture-billing")
    project.application_repositories.create!(application: "Checkout", repository: second)
    billing_state = {
      repository: second.name, environment: "develop", address: "aws_sqs_queue.billing",
      type: "aws_sqs_queue", resource_id: "billing", arn: "arn:aws:sqs:us-east-1:111111111111:billing"
    }
    IndexStore.new(project).replace_state("develop", "billing.tfstate", [billing_state])
    DriftFinding.create!(project: project, repository: second.name, environment: "develop",
                         address: "aws_sqs_queue.billing", tf_type: "aws_sqs_queue", first_seen_at: Time.current)
    context = ProjectContext.new(project)
    expect(ProjectSummary.new(context, environment: "develop").application("Checkout").drifted).to eq(2)

    get application_path("Checkout", env: "develop")
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Request flow", "<h2>billing</h2>", "<h2>shop</h2>")
    expect(response.body).not_to include("No Terraform state")
    resources = response.parsed_body.at_css('section[aria-labelledby="discovered-resources"]')
    expect(resources.text).to include("fixture-worker")
  end

  it "shows discovery-only services in both environments and state-backed services only in their environment" do
    account = project.aws_accounts.create!(name: "Fixture", account_id: "111111111111")
    repository = project.repositories.create!(name: "checkout", local_path: "/tmp/fixture-checkout")
    ecs = "arn:aws:ecs:us-east-1:111111111111:service/main"
    production = "#{ecs}/production-service"
    discovered = "#{ecs}/discovery-only-service"
    elb = "arn:aws:elasticloadbalancing:us-east-1:111111111111"
    balancer = "#{elb}:loadbalancer/app/fixture/a"
    group = "#{elb}:targetgroup/fixture/b"
    store = IndexStore.new(project)
    store.replace_inventory(account.slug, [
                              { arn: balancer, service: "elasticloadbalancing",
                                resource_type: "elasticloadbalancing:loadbalancer",
                                details: { "target_groups" => [group],
                                           "target_group_services" => { group => [production, discovered] } } },
                              { arn: production, service: "ecs", resource_type: "ecs:service" },
                              { arn: discovered, service: "ecs", resource_type: "ecs:service" }
                            ])
    rules = [balancer, discovered].map { |arn| { "arn" => arn } }
    project.set_setting(ProjectContext::CATEGORIES_KEY, { "categories" => { "checkout" => rules } }.to_yaml)
    state = { repository: repository.name, type: "aws_ecs_service" }
    store.replace_state(account.slug, "develop.tfstate", [
                          state.merge(environment: "develop", address: "aws_ecs_service.develop",
                                      arn: "#{ecs}/develop-service", attributes: { "name" => "develop-service" })
                        ])
    store.replace_state(account.slug, "production.tfstate", [
                          state.merge(environment: "production", address: "aws_ecs_service.production",
                                      arn: production, attributes: { "name" => "production-service" })
                        ])

    project_id = project.id
    HealthSignal.create!(project_id: project_id, account: account.slug, arn: production,
                         kind: "alarm", severity: "warning", message: "Production-only health hint")

    get application_path("checkout", env: "develop")
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("discovery-only-service")
    expect(response.body).not_to include("production-service", "Production-only health hint")
    expect(response.parsed_body.at_css(".stat b").text).to eq("1")
    expect(response.parsed_body.at_css("#discovered-resources").parent.text).to include("discovery-only-service")

    get application_path("checkout", env: "production")
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("production-service", "discovery-only-service", "Production-only health hint")
  end

  it "shows a state worker behind its discovered balancer even if the balancer is in another environment" do
    account = project.aws_accounts.create!(name: "Fixture", account_id: "111111111111")
    repo = project.repositories.create!(name: "checkout", local_path: "/tmp/fixture-checkout")
    service = "arn:aws:ecs:us-east-1:111111111111:service/main/shared-service"
    prefix = "arn:aws:elasticloadbalancing:us-east-1:111111111111:"
    balancer = "#{prefix}loadbalancer/app/shared-balancer/a"
    group = "#{prefix}targetgroup/fixture/b"
    cluster = "arn:aws:ecs:us-east-1:111111111111:cluster/main"
    security_group = "arn:aws:ec2:us-east-1:111111111111:security-group/sg-state"
    store = IndexStore.new(project)
    store.replace_inventory(account.slug, [
                              { arn: balancer, service: "elasticloadbalancing",
                                resource_type: "elasticloadbalancing:loadbalancer",
                                details: { "target_group_services" => { group => [service] } } },
                              { arn: service, service: "ecs", resource_type: "ecs:service" },
                              { arn: cluster, service: "ecs", resource_type: "ecs:cluster",
                                details: { "tasks_listed" => true } }
                            ])
    state = { repository: repo.name }
    network = [{ "security_groups" => ["sg-state"] }]
    store.replace_state(account.slug, "develop.tfstate", [
                          state.merge(environment: "develop", type: "aws_ecs_service",
                                      address: "aws_ecs_service.shared", arn: service,
                                      attributes: { "name" => "shared-service", "arn" => service, "desired_count" => 2,
                                                    "network_configuration" => network }),
                          state.merge(environment: "develop", type: "aws_security_group",
                                      address: "aws_security_group.state", arn: security_group, resource_id: "sg-state",
                                      attributes: { "id" => "sg-state", "name" => "state-support" })
                        ])
    store.replace_state(account.slug, "production.tfstate", [
                          state.merge(environment: "production", type: "aws_lb",
                                      address: "aws_lb.shared", arn: balancer)
                        ])

    get application_path("checkout", env: "develop")
    expect(response.body).to include("shared-balancer", "shared-service")
    nodes = response.parsed_body.css('.node[title="shared-service"]')
    expect(nodes.size).to eq(1)
    expect(nodes.first["class"]).to include("warn")
    expect(nodes.first["class"]).not_to include("foreign")
    expect(response.body).to include("0 of 2 desired", "state-support")
    expect(response.body).not_to include("Services without a load balancer", "No load balancer leads")
  end

  it "counts only resources in the selected environment on the category page" do
    account = project.aws_accounts.create!(name: "Fixture", account_id: "111111111111")
    repo = project.repositories.create!(name: "checkout", local_path: "/tmp/fixture-checkout",
                                        branches: { "develop" => "main" })
    arn = "arn:aws:sqs:us-east-1:111111111111:production-queue"
    row = { repository: repo.name, environment: "production", type: "aws_sqs_queue",
            address: "aws_sqs_queue.fixture", arn: arn }
    IndexStore.new(project).replace_state(account.slug, "production.tfstate", [row])

    get application_path("checkout", env: "develop")
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("0 resources")
    expect(response.body).not_to include("production-queue")
  end

  it "lists a discovered queue even when an EventBridge target carries its ARN in state" do
    account = project.aws_accounts.create!(name: "Fixture", account_id: "111111111111")
    repo = project.repositories.create!(name: "checkout", local_path: "/tmp/fixture-checkout")
    arn = "arn:aws:sqs:us-east-1:111111111111:fixture-queue"
    project.set_setting(ProjectContext::CATEGORIES_KEY, "categories:\n  checkout:\n    - arn: #{arn}")
    store = IndexStore.new(project)
    store.replace_inventory(account.slug, [{ arn: arn, service: "sqs", resource_type: "sqs:queue" }])
    target = { repository: repo.name, environment: "develop", arn: arn, type: "aws_cloudwatch_event_target",
               address: "aws_cloudwatch_event_target.fixture", attributes: { "arn" => arn } }
    store.replace_state(account.slug, "develop.tfstate", [target])

    get application_path("checkout")
    expect(response).to have_http_status(:ok)
    resources = response.parsed_body.at_css("#discovered-resources")
    expect(resources.parent.at_css("a[href='#{resource_for_path(arn)}']")).to be_present
  end
end
