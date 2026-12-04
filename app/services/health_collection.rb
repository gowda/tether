# frozen_string_literal: true

# Collects and replaces the health hints for an account.
class HealthCollection
  def run(account, session, run, commit:)
    signals = AccountHealth.new(account, session).signals
    commit.call do
      HealthSignal.transaction do
        HealthSignal.where(project: account.project, account: account.slug).delete_all
        signals.each { |signal| HealthSignal.create!(project: account.project, account: account.slug, **signal) }
      end
    end
    run.say("#{signals.size} health hints")
  end
end
