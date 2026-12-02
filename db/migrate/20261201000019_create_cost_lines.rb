class CreateCostLines < ActiveRecord::Migration[8.1]
  def change
    create_table :cost_lines do |t|
      t.references :project, null: false, foreign_key: true
      t.string :account, null: false
      t.date :month, null: false
      t.string :dimension, null: false
      t.string :key, null: false
      t.decimal :amount, precision: 14, scale: 4, null: false
      t.string :unit, null: false, default: "USD"
      t.index %i[project_id account month dimension key], unique: true, name: "index_cost_lines_unique"
    end
  end
end
