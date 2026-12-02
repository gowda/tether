class CreateCodeMappings < ActiveRecord::Migration[8.1]
  def change
    # A resource block in a repository and the AWS resources it describes in
    # one environment, with how sure Tether is.
    create_table :code_mappings do |t|
      t.references :project, null: false, foreign_key: true
      t.references :repository, null: false, foreign_key: true
      t.string :environment, null: false, default: ""
      t.string :branch, null: false
      t.string :path, null: false
      t.string :block_address, null: false
      t.string :terraform_type, null: false
      t.integer :first_line, null: false
      t.integer :last_line, null: false
      t.text :code
      t.string :level, null: false
      t.string :confirmed_by
      t.string :arns, array: true, null: false, default: []
      t.string :candidates, array: true, null: false, default: []
      t.timestamps
      t.index %i[repository_id environment path block_address], unique: true, name: "index_code_mappings_unique"
    end
  end
end
