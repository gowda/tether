# frozen_string_literal: true

# Resources no repository tracks and no category claims, grouped by a tag,
# with the categories their tags suggest.
class UncategorizedController < ApplicationController
  def show
    @view = UncategorizedView.new(project_context, service: params[:service], group_by: params[:group_by])
  end

  # Every resource of one suggested application, by service.
  def suggestion
    @suggestion = ApplicationSuggestions.new(project_context).find(params.expect(:id)) or raise ActiveRecord::RecordNotFound
  end
end
