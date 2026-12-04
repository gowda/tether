# frozen_string_literal: true

# The category rules of the project, kept in Tether: they say which
# application a resource without Terraform state belongs to.
class CategoriesController < ApplicationController
  def edit
    @yaml = project_context.categories_yaml
  end

  def update
    @yaml = params.expect(categories: [:yaml])[:yaml].to_s
    SourceLock.synchronize(current_project.id) do
      data = CategoryRules.validate!(@yaml)
      CategoryRules.validate_names!(current_project, data)
      current_project.set_setting(ProjectContext::CATEGORIES_KEY, @yaml)
    end
    redirect_to edit_categories_path
  rescue CategoryRules::Invalid => e
    @error = e.message
    render :edit, status: :unprocessable_content
  end

  # Adds rules: one suggested application under the chosen name, all of
  # them under their suggested names, or a category for the selected
  # resources.
  def accept
    SourceLock.synchronize(current_project.id) do
      @yaml = project_context.categories_yaml
      rules = CategoryRules.new(@yaml)
      add_rules(rules)
      rules.validate!(current_project)
      current_project.set_setting(ProjectContext::CATEGORIES_KEY, rules.to_yaml)
    end
    redirect_to params[:from] == "suggestion" ? application_path(chosen_category) : uncategorized_path
  rescue CategoryRules::Invalid => e
    @error = e.message
    render :edit, status: :unprocessable_content
  end

  private

  def add_rules(rules)
    suggestions = ApplicationSuggestions.new(project_context)
    if params[:arns].present?
      rules.add_arns(chosen_category, Array(params[:arns]))
    elsif params[:all]
      suggestions.list.each { |s| ApplicationSuggestions.accept(rules, s, s.name) }
    elsif (suggestion = suggestions.find(params.expect(:suggestion)))
      ApplicationSuggestions.accept(rules, suggestion, chosen_category)
    end
  end

  def chosen_category
    params.require(:category).strip
  end
end
