# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Code mappings" do
  include ActiveSupport::Testing::TimeHelpers

  around { |example| freeze_time { example.run } }
  let!(:tenant) { create_tenant }
  let(:project) { tenant[2] }
  let!(:account) { load_shop(project) }
  let(:repository) { project.repositories.find_by!(name: "shop") }
  let(:arns) { ProjectContext.new(project).items.select { |i| i.discovered && i.state.empty? }.first(2).map(&:arn) }
  let!(:mapping) do
    repository.code_mappings.create!(project: project, environment: "", path: "infra/main.tf", first_line: 1,
                                     last_line: 3, branch: "main", block_address: "aws_s3_bucket.assets",
                                     terraform_type: "aws_s3_bucket", level: "ambiguous", candidates: arns,
                                     code: "resource \"aws_s3_bucket\" \"assets\" {}\n")
  end

  before { sign_in_to(tenant[0], tenant[1]) }

  it "asks which resource an ambiguous block describes" do
    get application_path_for("shop")
    expect(response.body).to include("Which resource is it?", "add a Terraform state")
  end

  it "confirms the chosen resource in place" do
    patch code_mapping_path(mapping), params: { arn: arns.last }, headers: { "Accept" => Mime[:turbo_stream].to_s }
    expect(response.body).to include('method="morph"', "code_repository_#{repository.id}")
    expect(mapping.reload).to have_attributes(level: "confirmed", arns: [arns.last], confirmed_by: "person")
  end

  it "says under the list when nothing was chosen" do
    patch code_mapping_path(mapping), params: { arn: "" }, headers: { "Accept" => Mime[:turbo_stream].to_s }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Choose the resource this block describes from the list.")
  end

  it "shows the block on the resource it describes" do
    mapping.confirm!(arns.first)
    get resource_path(Tether::Slug.for(arns.first))
    expect(response.body).to include("Confirmed by you", "aws_s3_bucket.assets")
  end

  it "shows the commit the code was read at in a card, and when it was read" do
    mapping.update!(commit: { "sha" => "a1b2c3d4e5f6", "subject" => "Name the assets bucket", "author" => "Dana",
                              "authored_at" => "2026-11-30T10:00:00Z" }, read_at: 3.hours.ago)
    mapping.confirm!(arns.first)
    get resource_path(Tether::Slug.for(arns.first))
    expect(response.body).to include("a1b2c3d", "Name the assets bucket", 'role="tooltip"', "about 3 hours ago",
                                     'data-controller="local-time"')
    expect(response.body).to include("/blob/a1b2c3d4e5f6/infra/main.tf#L1-L3")
  end

  def application_path_for(name)
    "/apps/#{name.parameterize}"
  end
end
