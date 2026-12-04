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

  it "reserves the queue ARN for the queue when a state target shares it" do
    arn = "arn:aws:sqs:us-east-1:111111111111:fixture"
    state = { repository: "fixture", environment: "develop", arn: arn }
    context.store.replace_state("fixture-account", "fixture.tfstate", [
                                  state.merge(address: "aws_sqs_queue.fixture", type: "aws_sqs_queue"),
                                  state.merge(address: "aws_cloudwatch_event_target.fixture",
                                              type: "aws_cloudwatch_event_target")
                                ])

    [false, true].each do |discovered|
      if discovered
        context.store.replace_inventory("fixture-account", [{ arn: arn, service: "sqs", resource_type: "sqs:queue" }])
      end
      current = described_class.new(project)
      queue = current.find_item(arn)
      target = current.items.find { |item| item.service == "events" }
      expect(queue.service).to eq("sqs")
      expect(current.find_item_by_slug(Tether::Slug.for(arn))).to eq(queue)
      expect(current.find_item_by_slug(Tether::Slug.for(target.key))).to eq(target)
      expect(target.key).not_to eq(arn)
    end
  end
end
