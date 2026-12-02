# frozen_string_literal: true

# Reads, checks and adds to the category rules YAML of a project.
class CategoryRules
  class Invalid < StandardError; end

  def self.validate!(yaml)
    data = YAML.safe_load(yaml.to_s) || {}
    raise Invalid, "The file needs a top-level categories: key." unless data.is_a?(Hash) && data.key?("categories")

    Tether::Categories.new(data)
  rescue Psych::SyntaxError, Tether::Error => e
    raise Invalid, e.message
  end

  def initialize(yaml)
    @data = YAML.safe_load(yaml.to_s) || {}
    @data["categories"] ||= {}
  end

  def add_tag(category, key, value)
    add(category, { "tags" => { key => value } })
  end

  def add_arns(category, arns)
    arns.each { |arn| add(category, { "arn" => arn }) }
  end

  def to_yaml
    YAML.dump(@data)
  end

  private

  def add(category, rule)
    rules = (@data["categories"][category.to_s] ||= [])
    rules << rule unless rules.include?(rule)
  end
end
