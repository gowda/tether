class AddCommitToCodeMappings < ActiveRecord::Migration[8.1]
  def change
    # The commit of the branch the code was read at, and when it was read.
    change_table :code_mappings, bulk: true do |t|
      t.jsonb :commit, default: {}, null: false
      t.datetime :read_at
    end
  end
end
