class CreateRepositories < ActiveRecord::Migration[8.1]
  def change
    create_table :repositories do |t|
      t.references :project, null: false, foreign_key: true
      t.string :name, null: false
      # owner/name on GitHub, with the ID and default branch GitHub gave
      # when the repository was connected through the Tether GitHub App.
      t.string :github
      t.bigint :github_id
      t.string :default_branch
      # Development only: a checkout on this machine.
      t.string :local_path
      t.string :terraform_dir, null: false, default: "."
      t.jsonb :branches, null: false, default: {}
      t.timestamps
      t.index %i[project_id name], unique: true
      t.index %i[project_id github_id], unique: true
    end
  end
end
