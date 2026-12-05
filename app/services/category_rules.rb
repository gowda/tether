# frozen_string_literal: true

# Reads, checks and adds to the category rules YAML of a project.
class CategoryRules
  class Invalid < StandardError; end

  def self.validate!(yaml)
    data = YAML.safe_load(yaml.to_s) || {}
    raise Invalid, "The file needs a top-level categories: key." unless data.is_a?(Hash) && data.key?("categories")

    validate_data!(data)
    data
  rescue Psych::Exception => e
    raise Invalid, e.message
  end

  def self.validate_data!(data)
    Tether::Categories.new(data)
  rescue Tether::Error => e
    raise Invalid, e.message
  end

  def self.validate_names!(project, data)
    names = data.fetch("categories").keys
    existing = names + ApplicationNames.registered(project)
    names.each do |name|
      message = ApplicationNames.error(name, existing)
      raise Invalid, message if message
    end
  end

  def initialize(yaml)
    @data = self.class.validate!(yaml)
  end

  def validate!(project)
    self.class.validate_data!(@data)
    self.class.validate_names!(project, @data)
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
