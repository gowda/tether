class CreateStateSources < ActiveRecord::Migration[8.1]
  def change
    # The Terraform state of a repository in one environment: an uploaded
    # file, or an S3 object read through the role of the AWS account.
    create_table :state_sources do |t|
      t.references :repository, null: false, foreign_key: true
      t.references :aws_account, null: false, foreign_key: true
      t.string :environment, null: false
      t.string :key, null: false
      t.string :bucket
      t.string :object_key
      t.text :content
      t.integer :resources_count
      t.datetime :read_at
      t.string :error
      t.timestamps
      t.index %i[repository_id environment], unique: true
    end
  end
end
