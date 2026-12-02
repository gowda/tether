# The resources of a suggested application, the ones that say most about it
# first: entry points and compute, then data, then the rest.
module SuggestionsHelper
  SERVICE_ORDER = %w[cloudfront apigateway elasticloadbalancing ecs lambda ec2 rds dynamodb s3 sqs sns events
                     elasticache].freeze
  PER_SERVICE = 8

  # [service, the first items, how many more] in order of importance.
  def important_groups(items, per_service: PER_SERVICE)
    groups = items.group_by(&:service).sort_by do |service, list|
      [SERVICE_ORDER.index(service.to_s) || SERVICE_ORDER.size, -list.size, service.to_s]
    end
    groups.map do |service, list|
      sorted = list.sort_by { |item| item.name.to_s }
      shown = per_service ? sorted.first(per_service) : sorted
      [service, shown, list.size - shown.size]
    end
  end

  # "12 resources" or "12 resources and the 30 they own"
  def suggestion_size(suggestion)
    parts = ApplicationSuggestions.parts(project_context, suggestion)
    count = pluralize(number_with_delimiter(suggestion.items.size), "resource")
    parts.positive? ? "#{count} and the #{number_with_delimiter(parts)} they own" : count
  end

  def suggestion_services(items)
    services = important_groups(items).map { |service, _, _| Tether::Describer.service_name(service) }
    services.first(4).join(", ") + (services.size > 4 ? " and #{services.size - 4} more services" : "")
  end
end
