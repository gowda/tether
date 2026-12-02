# frozen_string_literal: true

require_relative "../../lib/tether/hosted_state_attributes"

class RemoveRawStateFromHostedIndex < ActiveRecord::Migration[8.1]
  class IndexedState < ActiveRecord::Base
    self.table_name = "state_resources"
  end

  def up
    IndexedState.find_each do |row|
      row.update_columns(tf_attributes: Tether::HostedStateAttributes.project(row.tf_attributes, type: row.tf_type))
    end
    remove_column :state_sources, :content
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
