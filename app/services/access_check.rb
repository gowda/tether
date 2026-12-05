# frozen_string_literal: true

# Checks that Tether can read an account: it assumes the role, confirms the
# account, then tries one read call per feature. Nothing is changed.
class AccessCheck
  Probe = Struct.new(:feature, :action, :ok, :message, keyword_init: true)

  def initialize(account, session: AwsSession.new(account))
    @account = account
    @session = session
  end

  def run(commit: ->(&write) { write.call })
    expected_identity = @account.attributes.values_at("role_arn", "external_id", "account_id")
    probes = [identity_probe]
    probes += feature_probes if probes.first.ok
    commit.call do
      @account.with_lock do
        if @account.attributes.values_at("role_arn", "external_id", "account_id") == expected_identity
          @account.update!(verification: { "ok" => probes.all?(&:ok), "probes" => probes.map(&:to_h) },
                           verified_at: Time.current)
        end
      end
    end
    probes
  end

  private

  def identity_probe
    identity = @session.sts.get_caller_identity
    if identity.account == @account.account_id
      Probe.new(feature: "Role", action: "sts:AssumeRole", ok: true, message: identity.arn)
    else
      Probe.new(feature: "Role", action: "sts:AssumeRole", ok: false,
                message: "credentials are for account #{identity.account}, expected #{@account.account_id}")
    end
  rescue Aws::Errors::ServiceError, Aws::Errors::MissingCredentialsError, AwsSession::UnverifiedAccount => e
    Probe.new(feature: "Role", action: "sts:AssumeRole", ok: false, message: e.message)
  end

  def feature_probes
    [discovery_probe, tasks_probe, *health_probes, cost_probe].compact
  end

  def discovery_probe
    probe("Discovery", "resource-explorer-2:ListResources") do
      @session.resource_explorer.list_resources(
        **{ view_arn: @account.resource_explorer_view_arn.presence, max_results: 1 }.compact
      )
    end
  end

  def tasks_probe
    probe("Running tasks", "ecs:ListClusters") { @session.ecs.list_clusters(max_results: 1) }
  end

  def health_probes
    balancers = probe("Health", "elasticloadbalancing:DescribeLoadBalancers") do
      @session.elb.describe_load_balancers(page_size: 1)
    end
    alarms = probe("Health", "cloudwatch:DescribeAlarms") { @session.cloudwatch.describe_alarms(max_records: 1) }
    [balancers, alarms]
  end

  def cost_probe
    probe("Cost", "ce:GetCostAndUsage") do
      @session.cost_explorer.get_cost_and_usage(
        time_period: { start: Date.current.beginning_of_month.to_s, end: Date.current.next_day.to_s },
        granularity: "MONTHLY", metrics: ["UnblendedCost"]
      )
    end
  end

  def probe(feature, action)
    yield
    Probe.new(feature: feature, action: action, ok: true, message: "allowed")
  rescue Aws::Errors::ServiceError => e
    Probe.new(feature: feature, action: action, ok: false, message: "#{e.class.name.demodulize}: #{e.message}")
  end
end
