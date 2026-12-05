class CreateCapabilities < ActiveRecord::Migration[8.1]
  def change
    create_table :capabilities do |t|
      t.references :project, null: false, foreign_key: true
      t.string :name, null: false
      t.string :categories, array: true, null: false, default: []
      t.timestamps
      t.index %i[project_id name], unique: true
    end
  end
end
