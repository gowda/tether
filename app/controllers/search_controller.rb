# frozen_string_literal: true

# Finds resources by name, ARN or tag value.
class SearchController < ApplicationController
  LIMIT = 200

  def show
    @query = params[:q].to_s.strip
    @results = @query.empty? ? [] : project_context.items.select { |item| match?(item, @query.downcase) }.first(LIMIT)
    @truncation = LIMIT if @results.size == LIMIT
  end

  private

  def match?(item, query)
    [item.name, item.arn, *item.tags.to_a.flatten].any? { |text| text.to_s.downcase.include?(query) }
  end
end
