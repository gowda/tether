# frozen_string_literal: true

# A business capability, such as Checkout, defined after resources are
# grouped: it names the applications and categories that serve it.
class Capability < ApplicationRecord
  belongs_to :project
  validates :name, presence: true, uniqueness: { scope: :project_id }
end
