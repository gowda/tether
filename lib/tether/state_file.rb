# frozen_string_literal: true

require "json"

module Tether
  # Parses a Terraform state file (format version 4) into one entry per
  # resource instance. Data sources come too, flagged by mode: they own
  # nothing, but they show what a repository connects to, such as a shared
  # load balancer.
  class StateFile
    Entry = Struct.new(:address, :module_path, :mode, :type, :name, :resource_id, :arn, :tags, :attributes,
                       keyword_init: true) do
      def managed?
        mode == "managed"
      end
    end

    def self.parse(json)
      new(JSON.parse(json)).entries
    end

    def initialize(data)
      version = data["version"]
      raise Error, "unsupported state version: #{version.inspect}" unless version == 4

      @resources = data.fetch("resources", [])
    end

    def entries
      @resources.flat_map do |resource|
        resource.fetch("instances", []).map { |instance| entry(resource, instance) }
      end
    end

    private

    def entry(resource, instance)
      attributes = instance.fetch("attributes", {}) || {}
      Entry.new(
        address: address(resource, instance["index_key"]),
        module_path: resource["module"],
        mode: resource["mode"],
        type: resource["type"],
        name: resource["name"],
        resource_id: attributes["id"]&.to_s,
        arn: attributes["arn"],
        tags: attributes["tags_all"] || attributes["tags"] || {},
        attributes: attributes
      )
    end

    def address(resource, index_key)
      prefix = resource["mode"] == "data" ? "data." : ""
      base = [resource["module"], "#{prefix}#{resource['type']}.#{resource['name']}"].compact.join(".")
      case index_key
      when nil then base
      when Integer then "#{base}[#{index_key}]"
      else "#{base}[#{index_key.to_s.inspect}]"
      end
    end
  end
end
