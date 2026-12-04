# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261201000024_scrub_subscription_endpoints")
require Rails.root.join("db/migrate/20261201000025_restore_ecr_repository_identity")

RSpec.describe "Hosted state identities" do
  let(:tenant) { create_tenant }
  let(:project) { tenant.last }
  let(:repository) { project.repositories.create!(name: "shop", local_path: "/tmp/shop") }
  let(:fixture) { Rails.root.join("spec/fixtures/hosted-identities.tfstate") }

  def expect_safe_topology
    sns = StateResource.find_by!(project: project, tf_type: "aws_sns_topic_subscription")
    expect(sns.tf_attributes["endpoint"]).to eq("https://receiver.example")
    expect(sns.tf_attributes.to_json).not_to include("invented-password", "invented-query")
    expect_ecr_edge
  end

  def expect_ecr_edge
    topology = ProjectContext.new(project).topology(repository.name, "develop")
    task = topology.nodes.find { |node| node.type == "aws_ecs_task_definition" }
    expect(task.children.map { |edge| edge.node.type }).to include("aws_ecr_repository")
  end

  it "scrubs uploaded URLs and keeps the task's ECR edge" do
    project.aws_accounts.create!(name: "Dev", account_id: "111111111111")
    sign_in_to(tenant[0], tenant[1])
    file = Rack::Test::UploadedFile.new(fixture, "application/json")
    post repository_state_sources_path(repository),
         params: { state_source: { file: file, environment: "develop" } },
         headers: { "Accept" => Mime[:turbo_stream].to_s }
    expect(response).to have_http_status(:ok)
    expect_safe_topology
  end

  it "keeps the previous upload and index when a replacement has only a version" do
    project.aws_accounts.create!(name: "Dev", account_id: "111111111111")
    sign_in_to(tenant[0], tenant[1])
    headers = { "Accept" => Mime[:turbo_stream].to_s }
    file = Rack::Test::UploadedFile.new(fixture, "application/json")
    path = repository_state_sources_path(repository)
    post path, params: { state_source: { file: file, environment: "develop" } }, headers: headers
    source = repository.state_sources.sole
    state_ids = StateResource.where(project: project).pluck(:id)

    invalid = Rack::Test::UploadedFile.new(
      StringIO.new('{"version":4}'), "application/json", original_filename: "bad.tfstate"
    )
    post path, params: { state_source: { file: invalid, environment: "develop" } }, headers: headers

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("must be a valid Terraform state file")
    expect(source.reload.read_at).to be_present
    expect(StateResource.where(project: project).pluck(:id)).to match_array(state_ids)

    empty = Rack::Test::UploadedFile.new(
      StringIO.new('{"version":4,"resources":[]}'), "application/json", original_filename: "empty.tfstate"
    )
    post path, params: { state_source: { file: empty, environment: "develop" } }, headers: headers
    expect(response).to have_http_status(:ok)
    expect(StateResource.where(project: project)).to be_empty
  end

  it "scrubs previously indexed URLs and recovers the ECR edge from its ARN" do
    Tether::StateFile.parse(fixture.read).each do |entry|
      StateResource.create!(
        project: project, account: "dev", state_key: "fixture.tfstate", repository: repository.name,
        environment: "develop", address: entry.address, block_address: entry.address, tf_type: entry.type,
        arn: entry.arn, tf_attributes: entry.attributes.except("repository_url")
      )
    end
    ScrubSubscriptionEndpoints.new.up
    RestoreEcrRepositoryIdentity.new.up
    expect_safe_topology
  end
end
