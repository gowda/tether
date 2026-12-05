class CreateApplicationRepositories < ActiveRecord::Migration[8.1]
  def change
    # The repository whose code describes an application of a project.
    create_table :application_repositories do |t|
      t.references :project, null: false, foreign_key: true
      t.string :application, null: false
      t.references :repository, null: false, foreign_key: true
      t.timestamps
    end
    add_index :application_repositories, %i[project_id application], unique: true
  end
end
