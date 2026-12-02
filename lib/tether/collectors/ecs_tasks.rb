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

      def collect(cluster_arns)
        cluster_arns.flat_map do |cluster|
          region = cluster.split(":")[3]
          client = @clients.call(region)
          task_arns(client, cluster).each_slice(100).flat_map do |arns|
            client.describe_tasks(cluster: cluster, tasks: arns, include: ["TAGS"]).tasks.map { |t| row(t, region) }
          end
        end
      end

      private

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
