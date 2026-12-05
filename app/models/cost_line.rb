# frozen_string_literal: true

# Monthly cost of one service or one tag value, from CostJob.
class CostLine < ApplicationRecord
  belongs_to :project
end
