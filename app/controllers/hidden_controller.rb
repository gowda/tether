# frozen_string_literal: true

# Resources AWS creates or manages for you, grouped by why they are hidden.
class HiddenController < ApplicationController
  def show
    @groups = project_context.hidden.group_by(&:reason).sort_by { |_, list| -list.size }
  end
end
