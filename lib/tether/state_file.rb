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
      raise Error, "state must be an object" unless data.is_a?(Hash)

      version = data["version"]
      raise Error, "unsupported state version: #{version.inspect}" unless version == 4

      raise Error, "state has no resources field" unless data.key?("resources")

      @resources = array_field(data, "resources")
    end

    def entries
      @resources.flat_map do |resource|
        validate_resource!(resource)
        array_field(resource, "instances").map { |instance| entry(resource, instance) }
      end
    end

    private

    def array_field(object, key)
      value = object.fetch(key, [])
      raise Error, "#{key} must be an array" unless value.is_a?(Array)

      value
    end

    def validate_resource!(resource)
      valid = resource.is_a?(Hash) && %w[type name].all? do |key|
        resource[key].is_a?(String) && !resource[key].empty?
      end
      raise Error, "invalid state resource" unless valid
    end

    def attributes_for(instance)
      raise Error, "invalid state resource instance" unless instance.is_a?(Hash)

      attributes = instance.fetch("attributes", {}) || {}
      raise Error, "instance attributes must be an object" unless attributes.is_a?(Hash)

      attributes
    end

    def entry(resource, instance)
      attributes = attributes_for(instance)
      tags = attributes["tags_all"] || attributes["tags"] || {}
      raise Error, "instance tags must be an object" unless tags.is_a?(Hash)

      arn = attributes["arn"]
      raise Error, "instance ARN must be a string" unless arn.nil? || arn.is_a?(String)

      Entry.new(
        address: address(resource, instance["index_key"]),
        module_path: resource["module"],
        mode: resource["mode"],
        type: resource["type"],
        name: resource["name"],
        resource_id: attributes["id"]&.to_s,
        arn: arn,
        tags: tags,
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
