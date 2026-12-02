class CreateDriftFindings < ActiveRecord::Migration[8.1]
  def change
    create_table :drift_findings do |t|
      t.references :project, null: false, foreign_key: true
      t.string :repository, null: false
      t.string :environment, null: false
      t.string :address, null: false
      t.string :tf_type, null: false
      t.jsonb :drift, null: false, default: []
      t.datetime :first_seen_at, null: false
      t.timestamps
      t.index %i[project_id repository environment address], unique: true, name: "index_drift_findings_unique"
    end
  end
end
