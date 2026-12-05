# frozen_string_literal: true

class BindGithubRepositoryGrants < ActiveRecord::Migration[8.1]
  def change
    add_column :github_installations, :repository_ids, :bigint, array: true, default: [], null: false
    add_column :repositories, :github_grant_id, :bigint
  end
end
