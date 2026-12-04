# frozen_string_literal: true

module Tether
  module Collectors
    # Lists the running tasks of ECS clusters. Resource Explorer does not list
    # tasks, so discovery asks ECS for them, cluster by cluster. It only
    # reads: ecs:ListTasks and ecs:DescribeTasks.
    class EcsTasks
      # clients: returns an ECS client for a region.
      def initialize(clients:)
        @clients = clients
      end

      def collect(cluster_arns, &on_complete)
        cluster_arns.flat_map do |cluster|
          region = cluster.split(":")[3]
          client = @clients.call(region)
          batches = describe_batches(client, cluster)
          on_complete&.call(cluster) if batches.all? { |arns, response| complete?(arns, response) }
          batches.flat_map { |_, response| Array(response.tasks).map { |task| row(task, region) } }
        end
      end

      private

      def describe_batches(client, cluster)
        task_arns(client, cluster).each_slice(100).map do |arns|
          [arns, client.describe_tasks(cluster: cluster, tasks: arns, include: ["TAGS"])]
        end
      end

      def complete?(arns, response)
        stopped, failed = Array(response.failures).partition { |failure| failure.reason == "MISSING" }
        accounted_for = Array(response.tasks).map(&:task_arn) + stopped.map(&:arn)
        failed.empty? && (arns - accounted_for).empty?
      end

      def task_arns(client, cluster)
        arns = []
        next_token = nil
        loop do
          page = client.list_tasks(**{ cluster: cluster, desired_status: "RUNNING", next_token: next_token }.compact)
          arns.concat(page.task_arns)
          next_token = page.next_token
          break unless next_token
        end
        arns
      end

      def row(task, region)
        {
          "arn" => task.task_arn, "service" => "ecs", "resource_type" => "ecs:task", "region" => region,
          "tags" => Array(task.tags).to_h { |tag| [tag.key, tag.value] },
          "details" => details(task)
        }
      end

      def details(task)
        {
          "cluster_arn" => task.cluster_arn, "group" => task.group,
          "task_definition_arn" => task.task_definition_arn, "last_status" => task.last_status,
          "health_status" => task.health_status, "started_at" => task.started_at&.utc&.iso8601,
          "availability_zone" => task.availability_zone, "launch_type" => task.launch_type,
          "cpu" => task.cpu, "memory" => task.memory, "private_ip" => private_ip(task)
        }.compact
      end

      def private_ip(task)
        details = Array(task.attachments).flat_map { |attachment| Array(attachment.details) }
        details.find { |detail| detail.name == "privateIPv4Address" }&.value
      end
    end
  end
end
