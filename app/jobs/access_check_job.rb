# Assumes an account's role and tries each read Tether needs.
class AccessCheckJob < TrackedJob
  def perform(account)
    track(account.project, "access", account.slug) do |run|
      AccessCheck.new(account).run.each do |probe|
        run.say("#{probe.ok ? 'ok' : 'FAILED'}  #{probe.feature}: #{probe.action} #{probe.message}")
      end
    end
  end
end
