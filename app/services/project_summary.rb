# frozen_string_literal: true

# Counts for the overview and the application header: what each
# application tracks, what needs attention, and the services in use.
class ProjectSummary
  App = Struct.new(:name, :repository, :tracked, :drifted, :signals, :cost, :capabilities, keyword_init: true)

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
    names = @project_context.repository_names + @project_context.linked_applications.values
    names.uniq.map { |name| application(name) }
  end

  def application(name)
    repository = @project_context.repository_for(name)
    App.new(name: name, repository: repository,
            tracked: @project_context.items_in(name).count { |item| %i[terraform code].include?(item.source) },
            drifted: drift.fetch(repository&.name || name, 0), signals: signals_for(name),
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

  def signals_for(name)
    arns = @project_context.items_in(name).to_set(&:arn)
    signals.select { |signal| arns.include?(signal.arn) }
  end
end
