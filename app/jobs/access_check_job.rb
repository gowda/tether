# frozen_string_literal: true

# Assumes an account's role and tries each read Tether needs.
class AccessCheckJob < TrackedJob
  def perform(account)
    track do |run|
      AccessCheck.new(account).run(commit: method(:commit_source)).each do |probe|
        run.say("#{probe.ok ? 'ok' : 'FAILED'}  #{probe.feature}: #{probe.action} #{probe.message}")
      end
    end
  end

  private

  def run_target(account)
    [account.project, "access", account.slug]
  end
end
