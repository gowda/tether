class CreateResourceBlocks < ActiveRecord::Migration[8.1]
  def change
    create_table :resource_blocks do |t|
      t.references :project, null: false, foreign_key: true
      t.string :repository, null: false
      t.string :environment, null: false
      t.string :block_address, null: false
      t.string :branch, null: false
      t.string :sha, null: false
      t.string :path, null: false
      t.integer :first_line, null: false
      t.integer :last_line, null: false
      t.text :code, null: false
      t.index %i[project_id repository environment block_address], unique: true, name: "index_resource_blocks_unique"
    end
  end
end
