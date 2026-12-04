# frozen_string_literal: true

require "json"

module Tether
  # Joins discovery, Terraform state and manual categories into one list of
  # resources, each with the tab it belongs to.
  #
  # - terraform: in a state file; the tab is the repository
  # - code: a resource block in a repository describes it; the tab is the
  #   repository
  # - manual: matched a rule in categories.yml; the tab is the category
  # - owned: part of a resource placed by one of the above, as a task
  #   definition of an ECS service; the tab is its owner's
  # - hidden: a dependency that AWS created, or account furniture
  # - uncategorized: everything else
  class Catalog
    class Item < Struct.new(:arn, :name, :service, :resource_type, :region, :tags, :details, :categories, :source,
                            :state, :discovered, :reason, :account, keyword_init: true)
      # Tags that say where a resource belongs come first.
      LEADING_TAGS = %w[environment application managed_by Name].freeze

      attr_writer :key

      def self.state_key(row)
        return row_key(row) if row["type"] == EVENT_TARGET_TYPE

        row["arn"] || row_key(row)
      end

      def self.row_key(row)
        JSON.generate(row.values_at("repository", "account", "environment", "address"))
      end

      def self.assign_keys(items)
        items.group_by(&:key).each_value do |matches|
          next if matches.one?

          primary = matches.min_by(&:arn_priority)
          (matches - [primary]).each { |item| item.key = item.alternate_key }
        end
        items
      end

      def alternate_key
        discovered ? JSON.generate([account, arn]) : self.class.row_key(state.first)
      end

      def arn_priority
        return 0 if discovered

        resource_type == EVENT_TARGET_TYPE ? 2 : 1
      end

      def key
        @key || (discovered ? arn : self.class.state_key(state.first))
      end

      def category = categories.first

      def pill_tags
        tags.to_h.reject { |key, _| key == "Name" || key.start_with?("aws:") }
            .sort_by { |key, _| [LEADING_TAGS.index(key) || LEADING_TAGS.size, key] }
      end
    end

    # Terraform types that live inside another resource. Resource Explorer
    # does not list them, so their absence from discovery says nothing.
    PART_TYPES = %w[
      aws_appautoscaling_policy aws_appautoscaling_target aws_cloudwatch_log_metric_filter
      aws_iam_role_policy aws_iam_role_policy_attachment aws_lb_listener_certificate aws_route53_record
      aws_s3_bucket_policy aws_sesv2_configuration_set_event_destination aws_sns_topic_policy
      aws_sns_topic_subscription aws_sqs_queue_policy aws_sqs_queue_redrive_policy
      aws_security_group_rule aws_vpc_security_group_ingress_rule aws_vpc_security_group_egress_rule
    ].freeze

    EVENT_TARGET_TYPE = "aws_cloudwatch_event_target"

    UNCATEGORIZED = "Uncategorized"
    HIDDEN = "Hidden"

    # code maps an ARN to the repository whose code describes it.
    # relations: how discovered resources own one another (Relations).
    # applications: repository names mapped to the applications they belong to.
    def initialize(store:, categories:, code: {}, relations: nil, applications: {})
      @state_rows = store.state_rows
      @inventory = store.inventory
      @categories = categories
      @code = code
      @relations = relations
      @applications = applications
      @labeler = Labeler.new
    end

    def items
      @items ||= Item.assign_keys(adopt(discovered_items) + undiscovered_state_items)
    end

    # Tabs in display order: repositories, manual categories, then the rest.
    def tabs
      grouped = Hash.new { |hash, name| hash[name] = [] }
      items.each { |item| item.categories.each { |name| grouped[name] << item } }
      order = grouped.keys.sort_by { |name| [grouped[name].map { |item| tab_rank(item) }.min, name] }
      order.to_h { |name| [name, grouped[name]] }
    end

    # The AWS service of a Terraform type, where the type name does not say it.
    SERVICES = [
      [/\Aaws_(lb|alb)/, "elasticloadbalancing"],
      [/\Aaws_cloudwatch_log/, "logs"],
      [/\Aaws_cloudwatch_event/, "events"],
      [/\Aaws_cloudwatch/, "cloudwatch"],
      [/\Aaws_appautoscaling/, "application-autoscaling"],
      [/\Aaws_service_discovery/, "servicediscovery"],
      [/\Aaws_ses/, "ses"],
      [/\Aaws_db_/, "rds"],
      [/\Aaws_(security_group|vpc|subnet|instance|eip|route_table|nat_gateway|internet_gateway|network)/,
       "ec2"]
    ].freeze

    Suggestion = Struct.new(:category, :value, :total, keyword_init: true)

    # Categories that the managed_by tags of Uncategorized resources suggest,
    # largest first. "auth-service/infra" suggests the category auth-service.
    def suggestions
      items.select { |item| item.source == :uncategorized && item.tags["managed_by"] }
           .group_by { |item| item.tags["managed_by"] }
           .map { |value, list| Suggestion.new(category: category_name(value), value: value, total: list.size) }
           .sort_by { |s| [-s.total, s.value] }
    end

    def suggestions_yaml
      lines = suggestions.group_by(&:category).flat_map do |category, list|
        ["  #{category}:", *list.map { |s| "    - tags: { managed_by: #{s.value} }" }]
      end
      "categories:\n#{lines.join("\n")}\n"
    end

    def self.service_for_terraform_type(type)
      SERVICES.find { |pattern, _| type.match?(pattern) }&.last || type.split("_")[1]
    end

    # The resource part of an ARN without its type prefix:
    # task-definition/shop-web:7 -> shop-web:7, parameter/shop/develop/KEY ->
    # shop/develop/KEY, function:shop -> shop.
    def self.short_name(arn)
      return arn unless arn.start_with?("arn:")

      resource = arn.split(":", 6).last.to_s
      if resource.include?("/") then resource.split("/", 2).last.delete_prefix("/")
      elsif resource.include?(":") then resource.split(":", 2).last
      else resource
      end
    end

    private

    def category_name(managed_by)
      managed_by.sub(%r{/infra(?=/|\z)}, "").tr("/", "-")
    end

    def tab_rank(item)
      { terraform: 0, code: 0, manual: 1, owned: 1, uncategorized: 2, hidden: 3 }.fetch(item.source)
    end

    def discovered_items
      @inventory.map do |resource|
        owners = state_for(resource)
        item = Item.new(arn: resource["arn"], name: display_name(resource["arn"], resource["tags"]),
                        service: resource["service"], resource_type: resource["resource_type"],
                        region: resource["region"], tags: resource["tags"], details: resource["details"] || {},
                        state: owners, discovered: true, account: resource["account"])
        categorize(item, resource)
      end
    end

    # An uncategorized part goes where its nearest placed owner went.
    def adopt(items)
      return items unless @relations

      by_arn = items.to_h { |item| [item.arn, item] }
      items.select { |item| item.source == :uncategorized }.each do |item|
        owner = placed_owner(item, by_arn)
        place(item, owner.categories, :owned, "part of #{owner.name}") if owner
      end
      items
    end

    def placed_owner(item, by_arn)
      owners = @relations.owners(item.arn).filter_map { |arn| by_arn[arn] }
      owners.find { |candidate| !%i[uncategorized hidden].include?(candidate.source) }
    end

    def undiscovered_state_items
      matched = @inventory.flat_map { |r| state_for(r) }.to_set(&:object_id)
      @state_rows.reject { |row| matched.include?(row.object_id) }
                 .group_by { |row| state_key(row) }
                 .map { |key, rows| state_item(key, rows) }
    end

    # State rows that describe one AWS resource share a key: a topic and its
    # policy share an ARN and a service. An event target carries the ARN of
    # its target, but another service, so it stays apart.
    def state_key(row)
      return Item.row_key(row) if row["type"] == EVENT_TARGET_TYPE || !row["arn"]

      "#{self.class.service_for_terraform_type(row['type'])}:#{row['arn']}"
    end

    def state_item(_key, rows)
      row = rows.first
      identifier = row["arn"] || row["resource_id"].to_s
      Item.new(arn: identifier, name: display_name(identifier, row["tags"]),
               service: self.class.service_for_terraform_type(row["type"]), resource_type: row["type"],
               region: row["arn"].to_s.split(":")[3], tags: row["tags"], details: {},
               categories: applications_of(rows.map { |entry| entry["repository"] }), source: :terraform,
               state: rows, discovered: false)
    end

    def categorize(item, resource)
      if item.state.any?
        place(item, applications_of(item.state.map { |row| row["repository"] }), :terraform)
      elsif (repository = @code[resource["arn"]])
        place(item, applications_of(Array(repository)), :code)
      elsif (category = @categories.category_for(resource))
        place(item, category, :manual)
      elsif (reason = hidden_reason(resource))
        place(item, HIDDEN, :hidden, reason)
      else
        place(item, UNCATEGORIZED, :uncategorized)
      end
    end

    def applications_of(repositories)
      repositories.flat_map { |repository| @applications.fetch(repository, [repository]) }.uniq
    end

    def place(item, category, source, reason = nil)
      item.categories = Array(category)
      item.source = source
      item.reason = reason
      item
    end

    def hidden_reason(resource)
      label = @labeler.label(resource)
      return label.reason unless label.kind == :orphan

      "older revision of a task definition" if old_revision?(resource)
    end

    # Each deploy registers a task definition revision; only the newest of a
    # family is in use or in state.
    def old_revision?(resource)
      return false unless resource["resource_type"] == "ecs:task-definition"

      family, revision = resource["arn"].rpartition(":").values_at(0, 2)
      revision.to_i < latest_revisions.fetch(family, 0)
    end

    def latest_revisions
      @latest_revisions ||= @inventory.select { |r| r["resource_type"] == "ecs:task-definition" }
                                      .each_with_object(Hash.new(0)) do |r, latest|
        family, revision = r["arn"].rpartition(":").values_at(0, 2)
        latest[family] = [latest[family], revision.to_i].max
      end
    end

    def state_for(resource)
      state_by_arn.fetch(normalized_arn(resource["arn"]), []) + id_matches(resource)
    end

    def state_by_arn
      @state_by_arn ||= @state_rows.select { |row| row["arn"] && row["type"] != EVENT_TARGET_TYPE }
                                   .group_by { |row| normalized_arn(row["arn"]) }
    end

    def normalized_arn(arn)
      arn.delete_suffix(":*")
    end

    def id_matches(resource)
      return [] if resource["account"].to_s.empty?

      arn = resource["arn"]
      short_id = inventory_id(resource)
      state_without_arns.values_at(arn, short_id).compact.flatten.uniq.select do |row|
        id_owner(row, short_id) == resource
      end
    end

    def state_without_arns
      @state_without_arns ||= @state_rows.reject { |row| row["arn"] }.group_by { |row| row["resource_id"] }
    end

    def id_owner(row, short_id)
      service = self.class.service_for_terraform_type(row["type"])
      candidates = inventory_by_id.fetch([row["account"], service, short_id], [])
      id = row["resource_id"]
      return candidates.find { |resource| resource["arn"] == id } if id.start_with?("arn:")
      return candidates.first if candidates.one?

      typed = candidates.select do |resource|
        type = resource["resource_type"].split(":").last.tr("-", "_")
        "_#{row['type']}_".include?("_#{type}_")
      end
      typed.first if typed.one?
    end

    def inventory_by_id
      @inventory_by_id ||= @inventory.group_by do |resource|
        [resource["account"], resource["arn"].split(":")[2], inventory_id(resource)]
      end
    end

    def inventory_id(resource)
      normalized_arn(resource["arn"]).split(%r{[:/]}).last
    end

    def display_name(arn, tags)
      (tags || {})["Name"] || self.class.short_name(arn.to_s)
    end
  end
end
