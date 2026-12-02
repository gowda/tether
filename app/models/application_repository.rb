# frozen_string_literal: true

# Links an application (a category of resources) to the repository whose
# code describes it. Several applications may share one repository.
class ApplicationRepository < ApplicationRecord
  belongs_to :project
  belongs_to :repository
  validates :application, presence: true, uniqueness: { scope: :project_id }
end
