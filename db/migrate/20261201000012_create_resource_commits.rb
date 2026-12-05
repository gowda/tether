class CreateResourceCommits < ActiveRecord::Migration[8.1]
  def change
    create_table :resource_commits do |t|
      t.references :project, null: false, foreign_key: true
      t.string :repository, null: false
      t.string :environment, null: false
      t.string :branch, null: false
      t.string :block_address, null: false
      t.string :sha, null: false
      t.string :authored_at, null: false
      t.string :author, null: false
      t.string :subject, null: false
      t.index %i[repository environment block_address]
    end
  end
end
