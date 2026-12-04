# frozen_string_literal: true

module Tether
  class Topology
    module Tasks
      def tasks_loaded?(node)
        return false unless node.type == "aws_ecs_service"

        identity = service_scope(node)
        return false unless identity

        partition, region, account, cluster = identity
        @sampled_clusters.include?("arn:#{partition}:ecs:#{region}:#{account}:cluster/#{cluster}")
      end

      def tasks(node)
        return [] unless node.type == "aws_ecs_service"

        identity = service_scope(node)
        identity ? @tasks.select { |task| task_scope(task) == identity } : []
      end

      private

      def service_scope(node)
        attributes = node.attributes
        service_arn = attributes["arn"] || attributes["id"]
        cluster = service_cluster(attributes["cluster"], service_arn)
        arn_zone = zone(service_arn) || zone(attributes["cluster"])
        name = attributes["name"] || service_arn.to_s.split("/").last
        [*arn_zone, cluster, "service:#{name}"] if arn_zone && cluster && name
      end

      def service_cluster(cluster, service_arn)
        cluster.to_s.split("/").last || service_arn.to_s[%r{:service/([^/]+)/}, 1]
      end

      def task_scope(task)
        details = task["details"] || {}
        return unless details.fetch("last_status", "RUNNING") == "RUNNING"

        cluster_arn = details["cluster_arn"]
        arn_zone = zone(task["arn"]) || zone(cluster_arn)
        cluster = cluster_arn.to_s.split("/").last
        [*arn_zone, cluster, details["group"]] if arn_zone && cluster
      end

      def zone(arn)
        kind, partition, service, region, account = arn.to_s.split(":", 6)
        [partition, region, account] if kind == "arn" && service == "ecs" && region && account
      end
    end
  end
end
