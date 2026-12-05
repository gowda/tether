# frozen_string_literal: true

class ScopeInventoryArnsToAccounts < ActiveRecord::Migration[8.1]
  def change
    remove_index :inventory_items, column: %i[project_id arn], unique: true
    add_index :inventory_items, %i[project_id account arn], unique: true
  end
end
