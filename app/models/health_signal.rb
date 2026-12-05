# frozen_string_literal: true

# Something about a live resource that needs attention, from HealthJob.
class HealthSignal < ApplicationRecord
  belongs_to :project
end
