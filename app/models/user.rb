# frozen_string_literal: true

# A person who signs in with Google.
class User < ApplicationRecord
  has_many :memberships, dependent: :destroy
  has_many :workspaces, through: :memberships

  normalizes :email, with: ->(email) { email.strip.downcase }
  validates :email, presence: true, uniqueness: true

  def active_memberships
    memberships.where(status: "active")
  end

  def projects
    Project.where(workspace_id: active_memberships.select(:workspace_id)).order(:name)
  end
end
