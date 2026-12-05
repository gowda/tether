class CreateInventoryItems < ActiveRecord::Migration[8.1]
  def change
    create_table :inventory_items do |t|
      t.references :project, null: false, foreign_key: true
      t.string :account, null: false
      t.string :arn, null: false
      t.string :service
      t.string :resource_type
      t.string :region
      t.jsonb :tags, null: false, default: {}
      t.jsonb :details, null: false, default: {}
      t.index %i[project_id arn], unique: true
    end
  end
end
