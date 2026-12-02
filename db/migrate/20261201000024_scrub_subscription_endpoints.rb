# frozen_string_literal: true

require_relative "../../lib/tether/hosted_state_attributes"

class ScrubSubscriptionEndpoints < ActiveRecord::Migration[8.1]
  class IndexedState < ActiveRecord::Base
    self.table_name = "state_resources"
  end

  def up
    IndexedState.where(tf_type: "aws_sns_topic_subscription").find_each do |row|
      projected = Tether::HostedStateAttributes.project(row.tf_attributes, type: row.tf_type)
      row.update_columns(tf_attributes: projected)
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
