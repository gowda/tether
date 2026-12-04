# frozen_string_literal: true

# Reads the last three months of cost for an account from Cost Explorer, by
# service and by the managed_by tag.
class CostJob < TrackedJob
  limits_concurrency key: ->(account, *) { "cost-#{account.id}" }, duration: COLLECTION_LIMIT

  DIMENSIONS = { "service" => { type: "DIMENSION", key: "SERVICE" },
                 "managed_by" => { type: "TAG", key: "managed_by" } }.freeze

  def perform(account, session: AwsSession.new(account))
    track do |run|
      period = { start: 2.months.ago.beginning_of_month.to_date.iso8601,
                 end: Date.current.next_month.beginning_of_month.iso8601 }
      rows = DIMENSIONS.flat_map do |dimension, group|
        collect_dimension(account, session.cost_explorer, period, dimension, group)
      end
      commit_source { commit_snapshot(account, rows) }
      run.say("#{rows.size} cost lines")
    end
  end

  private

  def run_target(account, *)
    [account.project, "cost", account.slug]
  end

  def collect_dimension(account, client, period, dimension, group)
    params = { time_period: period, granularity: "MONTHLY", metrics: ["UnblendedCost"], group_by: [group] }
    rows = []
    loop do
      page = client.get_cost_and_usage(**params)
      rows.concat(cost_rows(account, dimension, page))
      break if page.next_page_token.blank?

      params[:next_page_token] = page.next_page_token
    end
    rows
  end

  def cost_rows(account, dimension, page)
    page.results_by_time.flat_map do |result|
      month = Date.parse(result.time_period.start)
      result.groups.map { |entry| line(account, dimension, month, entry) }
    end
  end

  def commit_snapshot(account, rows)
    CostLine.transaction do
      CostLine.where(project: account.project, account: account.slug).delete_all
      CostLine.insert_all!(rows) if rows.any?
    end
  end

  # A tag group key reads "managed_by$value"; the value alone is kept.
  def line(account, dimension, month, group)
    metric = group.metrics["UnblendedCost"]
    { project_id: account.project_id, account: account.slug, month: month, dimension: dimension,
      key: group.keys.first.to_s.sub(/\A[^$]*\$/, ""), amount: metric.amount.to_d, unit: metric.unit }
  end
end
