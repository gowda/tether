# frozen_string_literal: true

require "cgi"
require "json"
require_relative "resource_facts/compute"
require_relative "resource_facts/network"
require_relative "resource_facts/traffic"

module Tether
  module Collectors
    # Adds what a person needs to understand each resource to its row's
    # details: the DNS name of a Cloud Map service, the domain of a hosted
    # zone, the port of a target group. Resource Explorer only gives ARNs and
    # tags. Every call is a read; a type whose call fails keeps its row as it is.
    class ResourceFacts
      include Compute
      include Network
      include Traffic

      GLOBAL = "us-east-1"

      # clients: (service, region) => an AWS client of that service.
      def initialize(clients:, progress: nil)
        @clients = clients
        @progress = progress || ->(_line) {}
      end

      def annotate(resources)
        @by_arn = resources.to_h { |r| [r["arn"], r] }
        @resources = resources
        %i[ecs_services service_discovery hosted_zones health_checks target_groups listener_rules distributions
           functions lambda_triggers queues security_groups security_group_rules network_interfaces roles alarms
           databases].each do |step|
          send(step)
        rescue Aws::Errors::ServiceError => e
          @progress.call("#{step.to_s.tr('_', ' ')}: #{e.message}")
        end
        name_security_groups
        resources
      end

      private

      def add(arn, facts)
        resource = @by_arn[arn]
        return unless resource

        resource["details"] = (resource["details"] || {}).merge(facts.compact.transform_keys(&:to_s))
      end

      def text(value)
        value.to_s.strip.empty? ? nil : value
      end

      def of_type(type) = @resources.select { |r| r["resource_type"] == type }
      def regions(type) = of_type(type).map { |r| r["region"] }.uniq
      def client(service, region) = @clients.call(service, region == "global" ? GLOBAL : region)
    end
  end
end
