# frozen_string_literal: true

# The Uncategorized page: resources filtered by service and grouped by the
# value of one tag, the largest group first and the untagged last. A part
# is listed under its owner, not on its own.
class UncategorizedView
  attr_reader :service, :group_by

  def initialize(project_context, service:, group_by:)
    @project_context = project_context
    @service = service.presence
    @group_by = group_by.presence || "managed_by"
  end

  def all
    @project_context.uncategorized
  end

  def items
    @items ||= begin
      filtered = service ? all.select { |item| item.service == service } : all
      arns = filtered.to_set(&:arn)
      filtered.reject { |item| @project_context.relations.owners(item.arn).any? { |arn| arns.include?(arn) } }
    end
  end

  def groups
    items.group_by { |item| item.tags[group_by] }.sort_by { |value, list| [value.nil? ? 1 : 0, -list.size] }
  end

  def services
    all.filter_map(&:service).uniq.sort
  end

  # The tag keys most resources carry, for the group-by choice.
  def tag_keys
    keys = all.flat_map { |item| item.tags.keys }.tally.sort_by { |_, count| -count }.first(12).map(&:first)
    keys.presence || ["managed_by"]
  end

  def suggestions
    @suggestions ||= ApplicationSuggestions.new(@project_context).list
  end
end
