# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProjectContext do
  let(:project) { create_tenant.last }
  let(:context) { described_class.new(project) }

  it "links an ARN-less state node to the discovered item that holds its row" do
    arn = "arn:aws:s3:::fixture-bucket"
    row = { repository: "fixture", environment: "develop", address: "aws_s3_bucket.fixture",
            resource_id: "fixture-bucket", type: "aws_s3_bucket" }
    context.store.replace_inventory("fixture-account", [{ arn: arn, service: "s3", resource_type: "s3:bucket" }])
    context.store.replace_state("fixture-account", "fixture.tfstate", [row])

    node = context.topology("fixture", "develop").nodes.sole
    expect(context.item_for_node(node)).to eq(context.find_item(arn))
  end
end
