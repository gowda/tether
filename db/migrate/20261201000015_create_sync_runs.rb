class CreateSyncRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :sync_runs do |t|
      t.references :project, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :subject, null: false
      t.string :status, null: false, default: "queued"
      t.text :log, null: false, default: ""
      t.string :error
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
      t.index %i[kind subject created_at]
    end
  end
end
