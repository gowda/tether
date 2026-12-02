# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Application flows" do
  let(:tenant) { create_tenant }
  let(:project) { tenant.last }

  before { sign_in_to(tenant[0], tenant[1]) }

  it "shows the discovered balancer, target group and ECS service without Terraform" do
    account = project.aws_accounts.create!(name: "Dev", account_id: "111111111111")
    project.set_setting(ProjectContext::CATEGORIES_KEY, "categories:\n  Checkout:\n    - tags: { application: shop }")
    lb = "arn:aws:elasticloadbalancing:us-east-1:111111111111:loadbalancer/app/shop-alb/a"
    group = "arn:aws:elasticloadbalancing:us-east-1:111111111111:targetgroup/shop-target/b"
    service = "arn:aws:ecs:us-east-1:111111111111:service/main/shop-web"
    rows = [
      { arn: lb, resource_type: "elasticloadbalancing:loadbalancer", service: "elasticloadbalancing",
        tags: { "application" => "shop" }, details: { "target_groups" => [group], "services" => [service] } },
      { arn: service, resource_type: "ecs:service", service: "ecs", details: { "target_groups" => [group] } }
    ]
    IndexStore.new(project).replace_inventory(account.slug, rows)

    get application_path("Checkout")
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("How a request reaches Checkout", "shop-web", "shop-target")
  end

  it "uses the linked repository and selected environment for state topology and drift" do
    load_shop(project)
    repository = project.repositories.sole
    project.application_repositories.create!(application: "Checkout", repository: repository)
    %w[develop production].each do |env|
      DriftFinding.create!(project: project, repository: repository.name, environment: env,
                           address: "aws_sqs_queue.#{env}", tf_type: "aws_sqs_queue", first_seen_at: Time.current)
    end
    context = ProjectContext.new(project)
    expect(ProjectSummary.new(context, environment: "develop").application("Checkout").drifted).to eq(1)

    get application_path("Checkout", env: "develop")
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Request flow")
    expect(response.body).not_to include("No Terraform state")
  end
end
