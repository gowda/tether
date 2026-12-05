class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :email, null: false, index: { unique: true }
      t.string :name
      t.boolean :platform_admin, null: false, default: false
      t.datetime :last_signed_in_at
      t.timestamps
    end
  end
end
