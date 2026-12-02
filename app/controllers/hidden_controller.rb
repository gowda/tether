# Resources AWS creates or manages for you, grouped by why they are hidden.
class HiddenController < ApplicationController
  def show
    @groups = workspace.hidden.group_by(&:reason).sort_by { |_, list| -list.size }
  end
end
