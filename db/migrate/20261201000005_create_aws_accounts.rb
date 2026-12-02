class CreateAwsAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :aws_accounts do |t|
      t.references :project, null: false, foreign_key: true
      t.string :name, null: false
      # Made from the name once; the stable key in jobs and the index.
      t.string :slug, null: false
      t.string :account_id, null: false
      t.string :region, null: false, default: "us-east-1"
      t.string :role_arn
      t.string :external_id, null: false
      t.string :resource_explorer_view_arn
      t.jsonb :verification, null: false, default: {}
      t.datetime :verified_at
      t.timestamps
      t.index %i[project_id name], unique: true
      t.index %i[project_id account_id], unique: true
      t.index %i[project_id slug], unique: true
    end
  end
end
