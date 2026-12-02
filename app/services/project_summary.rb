# Counts for the overview and the application header: what each
# application tracks, what needs attention, and the services in use.
class ProjectSummary
  App = Struct.new(:name, :repository, :tracked, :drifted, :signals, :cost, :capabilities, keyword_init: true)

  def initialize(workspace, environment:)
    @workspace = workspace
    @project = workspace.project
    @environment = environment
  end

  def tracked
    items.count { |item| %i[terraform code].include?(item.source) }
  end

  def uncategorized
    @workspace.uncategorized.size
  end

  def hidden
    @workspace.hidden.size
  end

  def applications
    (@workspace.repository_names + @workspace.linked_applications.values).uniq.map { |name| application(name) }
  end

  def application(name)
    App.new(name: name, repository: @workspace.repository_for(name),
            tracked: @workspace.items_in(name).size,
            drifted: drift.fetch(name, 0), signals: signals_for(name),
            cost: cost_report.any? ? cost_report.by_category.fetch(name, 0) : nil,
            capabilities: @project.capabilities.select { |c| c.categories.include?(name) }.map(&:name))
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
    @project.aws_accounts.filter_map { |a| @workspace.store.meta("discovery:#{a.account_id}") }.max
  end

  def cost_report
    @cost_report ||= CostReport.new(@project, @workspace)
  end

  private

  def items
    @workspace.items
  end

  def drift
    @drift ||= DriftFinding.where(project: @project).group(:repository).count
  end

  def signals_for(name)
    arns = @workspace.items_in(name).to_set(&:arn)
    signals.select { |signal| arns.include?(signal.arn) }
  end
end
