class CreateStateResources < ActiveRecord::Migration[8.1]
  def change
    create_table :state_resources do |t|
      t.references :project, null: false, foreign_key: true
      t.string :account, null: false
      t.string :state_key, null: false
      t.string :repository, null: false
      t.string :environment, null: false
      t.string :address, null: false
      t.string :block_address, null: false
      t.string :tf_type, null: false
      t.string :resource_id
      t.string :arn
      t.jsonb :tags, null: false, default: {}
      t.string :mode, null: false, default: "managed"
      t.jsonb :tf_attributes, null: false, default: {}
      t.index %i[account state_key]
      t.index :arn
      t.index :resource_id
      t.index %i[repository environment]
    end
  end
end
