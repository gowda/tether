# frozen_string_literal: true

require "rails_helper"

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

  it "keeps workers apart" do
    expect(flow.workers.map(&:type).uniq - ["aws_ecs_service"]).to be_empty
  end
end
