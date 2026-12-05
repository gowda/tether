# frozen_string_literal: true

# The Tether GitHub App installed for a project: which GitHub account it is
# on. Tether stores only this ID and asks GitHub for short-lived tokens.
class GithubInstallation < ApplicationRecord
  belongs_to :project
  validates :installation_id, presence: true, uniqueness: true
  validates :project_id, uniqueness: true
end
