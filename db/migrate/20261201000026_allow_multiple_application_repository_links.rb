# frozen_string_literal: true

class AllowMultipleApplicationRepositoryLinks < ActiveRecord::Migration[8.1]
  def change
    remove_index :application_repositories, column: %i[project_id application], unique: true
    add_index :application_repositories, %i[project_id application repository_id], unique: true
  end
end
