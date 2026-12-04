# frozen_string_literal: true

module Tether
  class Catalog
    module StateMatching
      private

      def state_for(resource)
        arn = resource["arn"]
        exact = state_by_arn.fetch(normalized_arn(arn), [])
        exact = exact.select { |row| row["account"] == resource["account"] } if @inventory_by_arn.fetch(arn).size > 1
        exact + id_matches(resource)
      end

      def state_by_arn
        @state_by_arn ||= @state_rows.select { |row| row["arn"] && row["type"] != EVENT_TARGET_TYPE }
                                     .group_by { |row| normalized_arn(row["arn"]) }
      end

      def normalized_arn(arn)
        arn.delete_suffix(":*")
      end

      def id_matches(resource)
        return [] if resource["account"].to_s.empty?

        arn = resource["arn"]
        short_id = inventory_id(resource)
        state_without_arns.values_at(arn, short_id).compact.flatten.uniq.select do |row|
          id_owner(row, short_id) == resource
        end
      end

      def state_without_arns
        @state_without_arns ||= @state_rows.reject { |row| row["arn"] }.group_by { |row| row["resource_id"] }
      end

      def id_owner(row, short_id)
        service = self.class.service_for_terraform_type(row["type"])
        candidates = inventory_by_id.fetch([row["account"], service, short_id], [])
        id = row["resource_id"]
        return candidates.find { |resource| resource["arn"] == id } if id.start_with?("arn:")
        return candidates.first if candidates.one?

        typed = candidates.select do |resource|
          type = resource["resource_type"].split(":").last.tr("-", "_")
          "_#{row['type']}_".include?("_#{type}_")
        end
        typed.first if typed.one?
      end

      def inventory_by_id
        @inventory_by_id ||= @inventory.group_by do |resource|
          [resource["account"], resource["arn"].split(":")[2], inventory_id(resource)]
        end
      end

      def inventory_id(resource)
        normalized_arn(resource["arn"]).split(%r{[:/]}).last
      end
    end
  end
end
