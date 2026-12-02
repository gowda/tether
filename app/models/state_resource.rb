class StateResource < ApplicationRecord
  belongs_to :project
  scope :managed, -> { where(mode: "managed") }
end
