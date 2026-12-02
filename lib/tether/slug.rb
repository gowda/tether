# frozen_string_literal: true

require "digest"

module Tether
  # A URL-friendly name for a resource, made from its ARN (or the id of a
  # resource only state knows): the service and resource in lowercase words,
  # then six characters of the ARN's digest so that the same name in another
  # account or region stays apart. The same ARN always gives the same slug.
  module Slug
    MAX_WORDS = 80

    def self.for(identifier)
      identifier = identifier.to_s
      words = readable(identifier).downcase.gsub(/[^a-z0-9]+/, "-")[0, MAX_WORDS].gsub(/\A-+|-+\z/, "")
      [(words unless words.empty?), Digest::SHA256.hexdigest(identifier)[0, 6]].compact.join("-")
    end

    def self.readable(identifier)
      return identifier unless identifier.start_with?("arn:")

      _arn, _partition, service, _region, _account, resource = identifier.split(":", 6)
      "#{service} #{resource}"
    end
  end
end
