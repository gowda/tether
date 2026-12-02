class CreateGithubInstallations < ActiveRecord::Migration[8.1]
  def change
    # The Tether GitHub App installed on a GitHub account for a project.
    create_table :github_installations do |t|
      t.references :project, null: false, foreign_key: true, index: { unique: true }
      t.bigint :installation_id, null: false, index: { unique: true }
      t.string :account_login, null: false
      t.string :account_type, null: false
      t.timestamps
    end
  end
end
