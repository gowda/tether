# frozen_string_literal: true

module Tether
  class Topology
    Node = Struct.new(:key, :type, :mode, :attributes, :rows, :placeholder, :children, :parents,
                      :routes, :owner, :folded, keyword_init: true) do
      # The identifier a topology node shares with its catalog item.
      def arn
        candidate = attributes["arn"]
        return candidate unless candidate.to_s.strip.empty?

        rows.first&.fetch("resource_id", nil) || attributes["id"]
      end

      def managed?
        mode == "managed"
      end

      def address
        rows.first&.fetch("address")
      end
    end
  end
end
