class CreateSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :settings do |t|
      t.references :project, null: false, foreign_key: true
      t.string :key, null: false
      t.text :value, null: false
      t.timestamps
      t.index %i[project_id key], unique: true
    end
  end
end
