# frozen_string_literal: true

require "rails_helper"

RSpec.describe CostReport do
  it "assigns a shared application once while retaining both capability totals" do
    project = create_tenant.last
    month = Date.current.beginning_of_month
    CostLine.create!(project: project, account: "dev", month: month,
                     dimension: "service", key: "Amazon S3", amount: 30, unit: "USD")
    CostLine.create!(project: project, account: "dev", month: month,
                     dimension: "managed_by", key: "uploads", amount: 20, unit: "USD")
    first = project.capabilities.create!(name: "First", categories: ["uploads"])
    second = project.capabilities.create!(name: "Second", categories: ["uploads"])
    report = described_class.new(project, ProjectContext.new(project))

    expect(report.by_capability).to eq(first => 20, second => 20)
    expect(report.unassigned).to eq(10)
  end
end
