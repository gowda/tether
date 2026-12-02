# frozen_string_literal: true

# Applications Tether suggests for Uncategorized resources, from AWS alone:
# a load balancer and everything behind it, then managed_by and application
# tags, then names that share a prefix. Each resource lands in at most one
# suggestion, the strongest that claims it. Suggestions list owners only:
# their parts follow them into the application.
class ApplicationSuggestions
  Suggestion = Struct.new(:id, :name, :reason, :items, :rule, keyword_init: true)

  TAGS = %w[managed_by application].freeze
  MIN_PREFIX_GROUP = 3
  GENERIC_PREFIXES = %w[aws default ecs eks cdk terraform tf main log logs alarm alarms dev develop staging stage
                        uat test prod production].freeze

  # The resources of a suggested application, the ones that say most about it
  # first: entry points and compute, then data, then the rest.
  SERVICE_ORDER = %w[cloudfront apigateway elasticloadbalancing ecs lambda ec2 rds dynamodb s3 sqs sns events
                     elasticache].freeze
  PER_SERVICE = 8

  def initialize(project_context)
    @project_context = project_context
  end

  def list
    @list ||= begin
      remaining = uncategorized_owners
      list = %i[chains tagged prefixed].flat_map do |finder|
        found = send(finder, remaining)
        claimed = found.flat_map(&:items).to_set(&:arn)
        remaining = remaining.reject { |item| claimed.include?(item.arn) }
        found
      end
      list.sort_by { |s| [-s.items.size, s.name] }
    end
  end

  # How many parts the owners in a suggestion bring with them.
  # Displayed as "12 resources" or "12 resources and the 30 they own".
  def self.size(project_context, suggestion)
    parts = suggestion.items.sum { |item| project_context.relations.parts(item.arn).size }
    [suggestion.items.size, parts]
  end

  def self.services(items)
    names = important_groups(items).map { |service, _, _| Tether::Describer.service_name(service) }
    [names.first(4), [names.size - 4, 0].max]
  end

  # [service, the first items, how many more] in order of importance.
  def self.important_groups(items, per_service: PER_SERVICE)
    groups = items.group_by(&:service).sort_by do |service, list|
      [SERVICE_ORDER.index(service.to_s) || SERVICE_ORDER.size, -list.size, service.to_s]
    end
    groups.map do |service, list|
      sorted = list.sort_by { |item| item.name.to_s }
      shown = per_service ? sorted.first(per_service) : sorted
      [service, shown, list.size - shown.size]
    end
  end

  def find(id)
    list.find { |suggestion| suggestion.id == id }
  end

  # Adds the rule of a suggestion to the project's categories, under the
  # name the workspace chose.
  def self.accept(rules, suggestion, name)
    if suggestion.rule[:tag]
      rules.add_tag(name, *suggestion.rule[:tag])
    else
      rules.add_arns(name, suggestion.rule[:arns])
    end
  end

  private

  # Uncategorized resources that no other uncategorized resource owns.
  def uncategorized_owners
    uncategorized = @project_context.uncategorized.to_set(&:arn)
    @project_context.uncategorized.reject do |item|
      item.resource_type == "ecs:task" ||
        @project_context.relations.owners(item.arn).any? { |arn| uncategorized.include?(arn) }
    end
  end

  def chains(items)
    by_arn = items.index_by(&:arn)
    @project_context.store.inventory.select { |row| row.dig("details", "target_groups") }.filter_map do |row|
      arns = [row["arn"], *%w[listeners target_groups services task_definitions].flat_map { |k| row["details"][k] }]
      members = arns.uniq.filter_map { |arn| by_arn[arn] }
      next if members.size < 2

      name = load_balancer_name(row["arn"])
      Suggestion.new(id: "chain-#{name.parameterize}", name: name, reason: "Load balancer #{name} and what it serves",
                     items: members, rule: { arns: members.map(&:arn) })
    end
  end

  def tagged(items)
    TAGS.flat_map do |key|
      found = tag_suggestions(items, key)
      items -= found.flat_map(&:items)
      found
    end
  end

  def tag_suggestions(items, key)
    groups = items.select { |item| item.tags[key].present? }.group_by { |item| item.tags[key] }
    groups.map do |value, list|
      Suggestion.new(id: "tag-#{key}-#{value.parameterize}", name: tag_name(value), reason: "Tagged #{key} = #{value}",
                     items: list, rule: { tag: [key, value] })
    end
  end

  def prefixed(items)
    items.group_by { |item| prefix(item) }.filter_map do |prefix, list|
      next if prefix.nil? || list.size < MIN_PREFIX_GROUP

      Suggestion.new(id: "prefix-#{prefix.parameterize}", name: prefix, reason: "Names starting with #{prefix}-",
                     items: list, rule: { arns: ["*[:/]#{prefix}[-_]*"] })
    end
  end

  # The first word of a resource's own name: shop-orders-dlq -> shop.
  def prefix(item)
    word = Tether::Catalog.short_name(item.arn).split("/").last.to_s.split(/[-_.]/).first.to_s.downcase
    word if word.length >= 3 && GENERIC_PREFIXES.exclude?(word) && word.match?(/\A[a-z][a-z0-9]*\z/)
  end

  # arn:...:loadbalancer/app/shop-alb/0123 -> shop
  def load_balancer_name(arn)
    arn.split("/")[2].to_s.sub(/[-_](alb|nlb|lb)\z/, "")
  end

  # "auth-service/infra" names the application auth-service.
  def tag_name(value)
    value.sub(%r{/infra(?=/|\z)}, "").tr("/", "-")
  end
end
