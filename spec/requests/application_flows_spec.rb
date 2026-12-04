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
  end
end
