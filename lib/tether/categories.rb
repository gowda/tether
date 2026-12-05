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

    RULE_KEYS = %w[tags arn resource_type].freeze
    SCALAR_TYPES = [String, Numeric, TrueClass, FalseClass, NilClass].freeze

    attr_reader :rules

    def self.load(path)
      return new({}) unless path && File.exist?(path)

      new(YAML.safe_load_file(path) || {})
    end

    def initialize(data)
      raise Error, "Expected a top-level categories map" unless data.is_a?(Hash) && (data.keys - ["categories"]).empty?

      categories = data.fetch("categories", {})
      raise Error, "Categories must be a map of names to rule lists" unless categories.is_a?(Hash)

      @rules = categories.flat_map { |category, rules| build_rules(category, rules) }
    end

    def names
      rules.map(&:category).uniq
    end

    def category_for(resource)
      rules.find { |rule| rule.match?(resource) }&.category
    end

    private

    def build_rules(category, rules)
      unless category.is_a?(String) && !category.strip.empty? && rules.is_a?(Array)
        raise Error, "Category #{category.inspect} must have a name and a list of rules"
      end

      rules.map { |rule| build_rule(category, rule) }
    end

    def build_rule(category, rule)
      unless rule.is_a?(Hash) && (rule.keys - RULE_KEYS).empty?
        raise Error, "Category #{category.inspect} has a rule that must be a map with only tags, arn or resource_type"
      end

      tags = rule.fetch("tags", {})
      validate_tags!(category, tags)
      arn = pattern(category, rule, "arn")
      resource_type = pattern(category, rule, "resource_type")
      if tags.empty? && arn.nil? && resource_type.nil?
        raise Error, "Category #{category.inspect} has a rule with no tags, arn or resource_type"
      end

      Rule.new(category: category, tags: tags.transform_values(&:to_s), arn: arn, resource_type: resource_type)
    end

    def validate_tags!(category, tags)
      valid = tags.is_a?(Hash) && tags.keys.all?(String) && tags.values.all? do |value|
        SCALAR_TYPES.any? { |type| value.is_a?(type) }
      end
      raise Error, "Category #{category.inspect} must use a map of scalar tag values" unless valid
    end

    def pattern(category, rule, key)
      return unless rule.key?(key)

      value = rule[key]
      raise Error, "Category #{category.inspect} must use a string for #{key}" unless value.is_a?(String)

      value unless value.strip.empty?
    end
  end
end
