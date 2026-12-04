# frozen_string_literal: true

require "rails_helper"

RSpec.describe HealthJob do
  let(:project) { create_tenant.last }
  let(:account) { project.aws_accounts.create!(name: "Fixture", account_id: "111111111111") }
  let(:runs) { project.sync_runs.where(kind: "health", subject: account.slug) }

  before do
    session = instance_double(AwsSession)
    health = instance_double(AccountHealth, signals: [])
    allow(AwsSession).to receive(:new).with(account).and_return(session)
    allow(AccountHealth).to receive(:new).with(account, session).and_return(health)
  end

  %w[queued running failed missing].each do |status|
    it "collects from the queue when its run is #{status}" do
      job = described_class.perform_later(account)
      run = runs.sole
      if status == "missing"
        run.destroy!
      else
        run.update_columns(status: status, updated_at: 3.hours.ago)
      end

      ActiveJob::Base.execute(job.serialize)

      finished = runs.find_by!(status: "succeeded")
      expect(finished.log).to include("0 health hints")
      if %w[queued running].include?(status)
        expect(finished.id).to eq(run.id)
      else
        expect(finished.id).not_to eq(run.id)
      end
    end
  end
end
