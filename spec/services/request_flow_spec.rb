# frozen_string_literal: true

require "rails_helper"
require_relative "../../lib/tether/hosted_state_attributes"

RSpec.describe RequestFlow do
  let(:rows) do
    Tether::StateFile.parse(Rails.root.join("spec/fixtures/flow.tfstate").read).map do |entry|
      { "repository" => "flow", "environment" => "develop", "address" => entry.address, "type" => entry.type,
        "mode" => entry.mode, "attributes" => entry.attributes, "tags" => entry.tags, "arn" => entry.arn }
    end
  end
  let(:flow) { described_class.new(Tether::Topology.new(rows)) }

  it "draws each path from a load balancer to its services" do
    expect(flow.rows).not_to be_empty
    expect(flow.rows.map { |row| row.load_balancer.type }.uniq).to eq(["aws_lb"])
    expect(flow.rows.filter_map(&:service).map(&:type).uniq).to eq(["aws_ecs_service"])
  end

  it "follows a listener's default target group alongside any explicit rules" do
    listener = rows.find { |row| row["type"] == "aws_lb_listener" }
    group = rows.find { |row| row["type"] == "aws_lb_target_group" }
    actions = [{ "type" => "forward", "target_group_arn" => group.fetch("arn") }]
    attributes = listener.fetch("attributes").merge("default_action" => actions)
    listener["attributes"] = Tether::HostedStateAttributes.project(attributes)

    with_rules = described_class.new(Tether::Topology.new(rows))
    expect(with_rules.rows.select(&:default_rule?).map { |row| row.service.type }).to eq(["aws_ecs_service"])
    expect(with_rules.rows.filter_map(&:rule)).not_to be_empty

    without_rules = rows.reject { |row| row["type"] == "aws_lb_listener_rule" }
    default = described_class.new(Tether::Topology.new(without_rules)).rows.find(&:default_rule?)
    expect(default.target_group.arn).to eq(group.fetch("arn"))
    expect(default.service.type).to eq("aws_ecs_service")
  end

  it "keeps workers apart" do
    expect(flow.workers.map(&:type).uniq - ["aws_ecs_service"]).to be_empty
  end
end
