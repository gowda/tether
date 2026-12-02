# frozen_string_literal: true

require "json"
require "time"

module Tether
  # The discovery contract: one JSON document per AWS account that lists every
  # resource in it. `tether discover` writes it from Resource Explorer; any
  # other tool that writes the same shape can feed Tether.
  #
  #   {
  #     "contract": "tether.discovery/v1",
  #     "account_id": "111111111111",
  #     "collected_at": "2026-12-01T06:00:00Z",
  #     "source": "resource-explorer-2",
  #     "resources": [
  #       { "arn": "...", "service": "sqs", "resource_type": "sqs:queue",
  #         "region": "us-east-1", "tags": { "app": "shop" } }
  #     ]
  #   }
  class Discovery
    CONTRACT = "tether.discovery/v1"
    REQUIRED = %w[arn service resource_type region].freeze

    attr_reader :account_id, :collected_at, :source, :resources

    def self.read(path)
      data = JSON.parse(File.read(path, encoding: "UTF-8"))
      unless data["contract"] == CONTRACT
        raise Error,
              "#{path}: contract is #{data['contract'].inspect}, expected #{CONTRACT}"
      end

      new(account_id: data.fetch("account_id"), collected_at: data.fetch("collected_at"),
          source: data.fetch("source", "unknown"), resources: data.fetch("resources").map { |r| validate(r, path) })
    end

    def self.validate(resource, path)
      missing = REQUIRED.reject { |key| resource[key] }
      raise Error, "#{path}: resource #{resource['arn'].inspect} lacks #{missing.join(', ')}" if missing.any?

      resource.merge("tags" => resource["tags"] || {})
    end

    def initialize(account_id:, collected_at:, source:, resources:)
      @account_id = account_id.to_s
      @collected_at = collected_at
      @source = source
      @resources = resources
    end

    def to_json(*)
      JSON.pretty_generate(
        "contract" => CONTRACT, "account_id" => account_id, "collected_at" => collected_at,
        "source" => source, "resources" => resources
      )
    end

    def write(path)
      File.write(path, "#{to_json}\n")
    end
  end
end
