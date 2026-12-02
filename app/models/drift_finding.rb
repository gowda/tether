# frozen_string_literal: true

# A resource whose live settings differ from its code, from DriftJob.
class DriftFinding < ApplicationRecord
  belongs_to :project
end
