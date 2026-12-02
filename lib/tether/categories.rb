# frozen_string_literal: true

require "yaml"

module Tether
  # Manual categorization, read from categories.yml. A category lists rules;
  # a resource joins the first category with a matching rule. Terraform state
  # always wins over these rules.
  #
  #   categories:
  #     redis-service:
  #       - tags: { managed_by: redis-service/infra }
  #     observability:
  #       - tags: { application: observability }
  #       - arn: "arn:aws:sns:*:*:cloudwatch-alarm-*"
  #       - resource_type: "cloudwatch:alarm"
  #
  # In one rule every key must match. A tag value of "*" matches any value.
  # An arn is a glob.
  class Categories
    Rule = Struct.new(:category, :tags, :arn, :resource_type, keyword_init: true) do
      def match?(resource)
        tags_match?(resource["tags"] || {}) &&
          (arn.nil? || File.fnmatch?(arn, resource["arn"])) &&
          (resource_type.nil? || resource_type == resource["resource_type"])
      end

      def tags_match?(resource_tags)
        tags.all? { |key, value| resource_tags.key?(key) && (value == "*" || resource_tags[key] == value) }
      end
    end

    attr_reader :rules

    def self.load(path)
      return new({}) unless path && File.exist?(path)

      new(YAML.safe_load_file(path) || {})
    end

    def initialize(data)
      @rules = data.fetch("categories", {}).flat_map do |category, rules|
        Array(rules).map do |rule|
          raise Error, "category #{category} has a rule with no tags, arn or resource_type" if rule.to_h.empty?

          Rule.new(category: category, tags: rule.fetch("tags", {}).transform_values(&:to_s),
                   arn: rule["arn"], resource_type: rule["resource_type"])
        end
      end
    end

    def names
      rules.map(&:category).uniq
    end

    def category_for(resource)
      rules.find { |rule| rule.match?(resource) }&.category
    end
  end
end
