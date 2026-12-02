# frozen_string_literal: true

class InventoryItem < ApplicationRecord
  belongs_to :project
end
