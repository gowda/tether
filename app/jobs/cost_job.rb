# frozen_string_literal: true

# Reads the last three months of cost for an account from Cost Explorer, by
# service and by the managed_by tag.
class CostJob < TrackedJob
  DIMENSIONS = { "service" => { type: "DIMENSION", key: "SERVICE" },
                 "managed_by" => { type: "TAG", key: "managed_by" } }.freeze

  def perform(account, session: AwsSession.new(account))
    track do |run|
      period = { start: 2.months.ago.beginning_of_month.to_date.iso8601,
                 end: Date.current.next_month.beginning_of_month.iso8601 }
      DIMENSIONS.each do |dimension, group|
        count = store(account, dimension, fetch(session.cost_explorer, period, group))
        run.say("#{count} #{dimension} lines")
      end
    end
  end

  private

  def run_target(account, *)
    [account.project, "cost", account.slug]
  end

  def fetch(client, period, group)
    client.get_cost_and_usage(time_period: period, granularity: "MONTHLY", metrics: ["UnblendedCost"],
                              group_by: [group]).results_by_time
  end

  def store(account, dimension, results)
    rows = results.flat_map do |result|
      month = Date.parse(result.time_period.start)
      result.groups.map { |group| line(account, dimension, month, group) }
    end
    CostLine.where(project: account.project, account: account.slug, dimension: dimension).delete_all
    CostLine.insert_all(rows.uniq { |r| r.values_at(:month, :key) }) if rows.any?
    rows.size
  end

  # A tag group key reads "managed_by$value"; the value alone is kept.
  def line(account, dimension, month, group)
    metric = group.metrics["UnblendedCost"]
    { project_id: account.project_id, account: account.slug, month: month, dimension: dimension,
      key: group.keys.first.to_s.sub(/\A[^$]*\$/, ""), amount: metric.amount.to_d, unit: metric.unit }
  end
end
