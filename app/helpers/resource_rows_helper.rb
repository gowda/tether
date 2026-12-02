# A resource row: what the resource is for a person, and its tags as pills.
module ResourceRowsHelper
  # Tags that say where a resource belongs come first.
  LEADING_TAGS = %w[environment application managed_by Name].freeze
  PILLS = 3

  def describe_item(item)
    Tether::Describer.new.describe(resource_type: item.resource_type, arn: item.arn, details: item.details,
                                   tags: item.tags)
  end

  # How a resource relates to others, as { "Label" => [[name, arn], ...] }:
  # what it owns and uses, what uses it and where its traffic comes from.
  # Links its description already shows are left out.
  def relation_lines(item, described = describe_item(item))
    shown = described.related.values.flatten(1).map(&:last)
    lines = relation_arns(project_context.relations, item.arn, shown).reject { |_, arns| arns.empty? }
    lines.transform_values { |arns| arns.map { |arn, note| related_link(arn, note) } }
  end

  def relation_arns(relations, arn, shown)
    {
      "Part of" => [relations.owner_of(arn)].compact,
      "Owns" => relations.owned(arn).reject { |owned| hidden?(owned) } - shown,
      "Uses" => relations.uses(arn) - shown,
      "Used by" => relations.used_by(arn),
      "Reached from" => relations.traffic_in(arn).map { |c| [c.from, c.note] },
      "Sends to" => relations.traffic_out(arn).map { |c| [c.to, c.note] }
    }
  end

  # Up to a few links of a relation line, then how many more.
  def relation_links(links, limit: 3)
    shown = (limit ? links.first(limit) : links).map { |name, arn| link_to(name, resource_path_for(arn)) }
    shown << "#{links.size - limit} more" if limit && links.size > limit
    safe_join(shown, ", ")
  end

  delegate :service_name, to: :"Tether::Describer"

  def related_link(arn, note = nil)
    related = project_context.find_item(arn)
    name = related ? describe_item(related).title : Tether::Catalog.short_name(arn)
    [note ? "#{name} (#{note})" : name, arn]
  end

  def hidden?(arn)
    project_context.find_item(arn)&.source == :hidden
  end

  def tag_pills(tags)
    sorted = pill_tags(tags)
    return if sorted.empty?

    pills = sorted.first(PILLS).map { |key, value| tag.span(value, class: "pill", title: "#{key}: #{value}") }
    rest = sorted.drop(PILLS)
    pills << more_pills(rest) if rest.any?
    safe_join(pills)
  end

  def pill_tags(tags)
    tags.to_h.reject { |key, _| key == "Name" || key.start_with?("aws:") }
        .sort_by { |key, _| [LEADING_TAGS.index(key) || LEADING_TAGS.size, key] }
  end

  def more_pills(rest)
    list = safe_join(rest.map { |key, value| tag.div(safe_join([tag.b(key), " ", value])) })
    tag.details(class: "pill-more") do
      safe_join([tag.summary("+#{rest.size}", class: "pill", title: "More tags"), tag.div(list, class: "pill-list")])
    end
  end
end
