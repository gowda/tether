class CreateHealthSignals < ActiveRecord::Migration[8.1]
  def change
    create_table :health_signals do |t|
      t.references :project, null: false, foreign_key: true
      t.string :account, null: false
      t.string :arn, null: false
      t.string :kind, null: false
      t.string :severity, null: false, default: "warning"
      t.string :message, null: false
      t.jsonb :data, null: false, default: {}
      t.timestamps
      t.index %i[account arn]
    end
  end
end
