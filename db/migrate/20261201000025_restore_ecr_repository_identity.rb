# frozen_string_literal: true

require_relative "../../lib/tether/hosted_state_attributes"

class RestoreEcrRepositoryIdentity < ActiveRecord::Migration[8.1]
  class IndexedState < ActiveRecord::Base
    self.table_name = "state_resources"
  end

  def up
    IndexedState.where(tf_type: "aws_ecr_repository").find_each do |row|
      attributes = row.tf_attributes
      identity = Tether::HostedStateAttributes.ecr_identity(attributes["repository_url"], row.arn || attributes["arn"])
      row.update_columns(tf_attributes: attributes.except("repository_url").merge("repository_url" => identity).compact)
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
