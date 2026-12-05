# frozen_string_literal: true

# The category rules of the project, kept in Tether: they say which
# application a resource without Terraform state belongs to.
class CategoriesController < ApplicationController
  def edit
    @yaml = project_context.categories_yaml
  end

  def update
    @yaml = params.expect(categories: [:yaml])[:yaml].to_s
    CategoryChanges.new(project_context).replace(@yaml)
    redirect_to edit_categories_path
  rescue CategoryRules::Invalid => e
    @error = e.message
    render :edit, status: :unprocessable_content
  end

  # Adds rules: one suggested application under the chosen name, all of
  # them under their suggested names, or a category for the selected
  # resources.
  def accept
    changes = CategoryChanges.new(project_context)
    changes.accept(arns: params[:arns], all: params[:all], suggestion: -> { params.expect(:suggestion) }) do
      chosen_category
    end
    redirect_to params[:from] == "suggestion" ? application_path(chosen_category) : uncategorized_path
  rescue CategoryRules::Invalid => e
    @yaml = changes.yaml
    @error = e.message
    render :edit, status: :unprocessable_content
  end

  private

  def chosen_category
    params.require(:category).strip
  end
end
