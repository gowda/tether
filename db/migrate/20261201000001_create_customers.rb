class CreateCustomers < ActiveRecord::Migration[8.1]
  def change
    create_table :customers do |t|
      t.string :name, null: false
      t.string :slug, null: false, index: { unique: true }
      # Google Workspace domains whose accounts may sign in, set by the
      # customer's admin. Membership still decides who gets in.
      t.string :sso_domains, array: true, null: false, default: []
      t.timestamps
    end
  end
end
