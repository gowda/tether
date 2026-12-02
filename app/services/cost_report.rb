# frozen_string_literal: true

# Monthly cost by application and capability. Cost Explorer splits a bill
# by the managed_by tag; each tag value maps to the application it names.
class CostReport
  def initialize(project, project_context, month: nil)
    @project = project
    @project_context = project_context
    @month = month.present? ? Date.parse("#{month}-01") : months.first
  rescue Date::Error
    @month = months.first
  end

  attr_reader :month

  def months
    @months ||= CostLine.where(project: @project).distinct.order(month: :desc).pluck(:month)
  end

  delegate :any?, to: :lines

  def total
    lines.where(dimension: "service").sum(:amount)
  end

  def previous_total
    previous = months.find { |m| month && m < month }
    previous ? CostLine.where(project: @project, month: previous, dimension: "service").sum(:amount) : nil
  end

  def by_service
    lines.where(dimension: "service").group(:key).sum(:amount).sort_by { |_, amount| -amount }.to_h
  end

  # Cost per application or category, from the managed_by tag.
  def by_category
    @by_category ||= lines.where(dimension: "managed_by").each_with_object(Hash.new(0)) do |line, sums|
      sums[category_for(line.key)] += line.amount
    end
  end

  def by_capability
    @project.capabilities.order(:name).index_with do |capability|
      capability.categories.sum { |name| by_category.fetch(name, 0) }
    end
  end

  def assigned
    @project.capabilities.flat_map(&:categories).uniq.sum { |name| by_category.fetch(name, 0) }
  end

  def unassigned
    any? ? total - assigned : nil
  end

  def unit
    lines.first&.unit || "USD"
  end

  private

  def lines
    CostLine.where(project: @project, month: month)
  end

  # "shop/infra" or "shop" names the shop
  # application; an empty tag value is spend no tag claims.
  def category_for(value)
    return "untagged" if value.blank?

    name = value.sub(%r{/infra(?=/|\z)}, "")
    repositories.include?(name) ? name : name.tr("/", "-")
  end

  def repositories
    @repositories ||= @project_context.repository_names.to_set
  end
end
