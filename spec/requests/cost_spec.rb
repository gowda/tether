# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Cost report" do
  it "renders grouped service totals across two accounts" do
    workspace, owner, project = create_tenant
    sign_in_to(workspace, owner)
    %w[develop production].each_with_index do |name, index|
      account = project.aws_accounts.create!(name: name, account_id: "11111111111#{index}")
      CostLine.create!(project: project, account: account.slug, month: Date.current.beginning_of_month,
                       dimension: "service", key: "Amazon S3", amount: 12, unit: "USD")
    end

    get cost_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Amazon S3", "$24.00")
  end
end
