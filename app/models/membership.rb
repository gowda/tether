# A person's place in a customer: a role, and whether they may sign in.
class Membership < ApplicationRecord
  ROLES = %w[owner admin member].freeze
  STATUSES = %w[active suspended].freeze

  belongs_to :customer
  belongs_to :user

  validates :role, inclusion: { in: ROLES }
  validates :status, inclusion: { in: STATUSES }
end
