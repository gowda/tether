# frozen_string_literal: true

# Counts for the overview and the application header: what each
# application tracks, what needs attention, and the services in use.
class ProjectSummary
  App = Struct.new(:name, :repositories, :tracked, :drifted, :signals, :health, :cost, :capabilities,
                   keyword_init: true)

  def initialize(project_context, environment:)
    @project_context = project_context
    @project = project_context.project
    @environment = environment
  end

  def tracked
    items.count { |item| %i[terraform code].include?(item.source) }
  end

  def uncategorized
    @project_context.uncategorized.size
  end

  def hidden
    @project_context.hidden.size
  end

  def applications
    names = @project_context.repository_names + @project_context.linked_applications.values.flatten
    names.uniq.map { |name| application(name) }
  end

  def application(name)
    repositories = @project_context.repositories_for(name)
    repository_names = repositories.map(&:name).presence || [name]
    resources = @project_context.items_in(name)
    arns = resources.to_set(&:arn)
    App.new(name: name, repositories: repositories,
            tracked: resources.count { |item| %i[terraform code].include?(item.source) },
            drifted: repository_names.sum { |repository| drift.fetch(repository, 0) }, signals: hints_for(arns),
            health: health_for(resources), cost: application_cost(name), capabilities: capabilities_for(name))
  end

  def drifted
    drift.values.sum
  end

  def signals
    @signals ||= HealthSignal.where(project: @project).order(:severity, :created_at).to_a
  end

  def unassigned_cost
    cost_report.unassigned
  end

  # AWS services with at least one resource outside Hidden, most used first.
  def services
    items.reject { |item| item.source == :hidden }.group_by(&:service).compact
         .map { |service, list| [service, list.size] }.sort_by { |service, n| [-n, service.to_s] }
  end

  def discovered_at
    value = @project.aws_accounts.filter_map { |a| @project_context.store.meta("discovery:#{a.account_id}") }.max
    Time.zone.parse(value)&.to_time if value
  end

  def cost_report
    @cost_report ||= CostReport.new(@project, @project_context)
  end

  private

  def items
    @project_context.items
  end

  def drift
    @drift ||= begin
      scope = DriftFinding.where(project: @project)
      scope = scope.where(environment: @environment) if @environment
      scope.group(:repository).count
    end
  end

  def application_cost(name)
    cost_report.by_category.fetch(name, 0) if cost_report.any?
  end

  def capabilities_for(name)
    @project.capabilities.select { |c| c.categories.include?(name) }.map(&:name)
  end

  def hints_for(arns)
    signals.select { |signal| signal.kind != "unavailable" && arns.include?(signal.arn) }
  end

  def health_for(resources)
    return if resources.empty?

    by_arn = resources.to_h { |item| [item.arn, locations_for(item)] }
    locations = by_arn.values.flatten(1).to_set
    accounts = locations.to_set(&:first)
    return :unavailable unless accounts.subset?(sampled_accounts)

    unavailable_signals.any? { |signal| covers?(signal, by_arn, locations) } ? :unavailable : :healthy
  end

  def sampled_accounts
    @sampled_accounts ||= @project.sync_runs.where(kind: "health", status: "succeeded").distinct.pluck(:subject).to_set
  end

  def unavailable_signals
    @unavailable_signals ||= signals.select { |signal| signal.kind == "unavailable" }
  end

  def covers?(signal, by_arn, locations)
    direct = by_arn[signal.arn]
    return true if direct && (direct.empty? || direct.any? { |account, _| account == signal.account })

    locations.any? do |account, region|
      signal.account == account &&
        ["health:#{account}:discovery", "health:#{account}:alarms:#{region}"].include?(signal.arn)
    end
  end

  def locations_for(item)
    inventory = inventory_locations[item.arn]
    return inventory if inventory

    region, account_id = item.arn.to_s.split(":", 6).values_at(3, 4)
    region = item.region.presence || region.presence
    account = accounts_by_id[account_id]
    return [[account, region]] if account

    item.state.filter_map { |row| [row["account"], region] if row["account"].present? }
  end

  def inventory_locations
    @inventory_locations ||= InventoryItem.where(project: @project).pluck(:arn, :account, :region)
                                          .group_by(&:first).transform_values { |rows| rows.map { |row| row.drop(1) } }
  end

  def accounts_by_id
    @accounts_by_id ||= @project.aws_accounts.pluck(:account_id, :slug).to_h
  end
end
