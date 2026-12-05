# frozen_string_literal: true

class ApplicationRepository < ApplicationRecord
  belongs_to :project
  belongs_to :repository
  validates :application, presence: true, uniqueness: { scope: %i[project_id repository_id] }
end
