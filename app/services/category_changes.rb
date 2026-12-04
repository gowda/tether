# frozen_string_literal: true

# Validates and writes category rules while holding the project lock.
class CategoryChanges
  attr_reader :yaml

  def initialize(project_context)
    @project_context = project_context
    @project = project_context.project
  end

  def replace(yaml)
    SourceLock.synchronize(@project.id) do
      data = CategoryRules.validate!(yaml)
      CategoryRules.validate_names!(@project, data)
      @project.set_setting(ProjectContext::CATEGORIES_KEY, yaml)
    end
  end

  def accept(arns:, all:, suggestion:, &category)
    SourceLock.synchronize(@project.id) do
      @yaml = @project_context.categories_yaml
      rules = CategoryRules.new(@yaml)
      add_rules(rules, arns: arns, all: all, suggestion: suggestion, &category)
      rules.validate!(@project)
      @project.set_setting(ProjectContext::CATEGORIES_KEY, rules.to_yaml)
    end
  end

  private

  def add_rules(rules, arns:, all:, suggestion:)
    suggestions = ApplicationSuggestions.new(@project_context)
    if arns.present?
      rules.add_arns(yield, Array(arns))
    elsif all
      suggestions.list.each { |item| ApplicationSuggestions.accept(rules, item, item.name) }
    elsif (item = suggestions.find(suggestion.call))
      ApplicationSuggestions.accept(rules, item, yield)
    end
  end
end
