# frozen_string_literal: true

# Small named values of a project, such as its category rules.
class Setting < ApplicationRecord
  belongs_to :project
end
