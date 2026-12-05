# frozen_string_literal: true

module Tether
  module Collectors
    # Follows each load balancer to its listeners, target groups and the ECS
    # services behind them, and records that chain on the load balancer's
    # row. A chain is how an application looks from AWS alone. It only reads:
    # DescribeListeners, DescribeTargetGroups, ecs:ListServices and
    # ecs:DescribeServices.
    class LoadBalancerChains
      # elb, ecs: return a client of that service for a region.
      def initialize(elb:, ecs:, progress: nil)
        @elb = elb
        @ecs = ecs
        @progress = progress || ->(_line) {}
      end

      def annotate(resources)
        services = services_by_target_group(resources)
        resources.each do |resource|
          next unless resource["arn"].include?(":loadbalancer/")

          resource["details"] = (resource["details"] || {}).merge(chain(resource, services))
        end
        @progress.call("load balancers: followed #{resources.count { |r| r['arn'].include?(':loadbalancer/') }}")
        resources
      end

      private

      def chain(resource, services)
        client = @elb.call(resource["region"])
        listeners = client.describe_listeners(load_balancer_arn: resource["arn"]).listeners.map(&:listener_arn)
        groups = client.describe_target_groups(load_balancer_arn: resource["arn"]).target_groups
                       .map(&:target_group_arn)
        chain_details(listeners, groups, services)
      rescue Aws::Errors::ServiceError => e
        @progress.call("load balancer #{resource['arn']}: #{e.message}")
        {}
      end

      def chain_details(listeners, groups, services)
        memberships = groups.to_h { |group| [group, services.fetch(group, []).uniq] }
        behind = memberships.values.flatten(1).uniq
        { "listeners" => listeners, "target_groups" => groups,
          "target_group_services" => memberships.transform_values { |members| members.map(&:first) },
          "services" => behind.map(&:first), "task_definitions" => behind.map(&:last) }
      end

      # Target group ARN => [[service ARN, task definition ARN], ...]
      def services_by_target_group(resources)
        clusters = resources.select { |r| r["resource_type"] == "ecs:cluster" }
        clusters.each_with_object(Hash.new { |h, k| h[k] = [] }) do |cluster, index|
          each_service(cluster) do |service|
            service.load_balancers.each do |lb|
              index[lb.target_group_arn] << [service.service_arn, service.task_definition] if lb.target_group_arn
            end
          end
        end
      end

      def each_service(cluster, &block)
        client = @ecs.call(cluster["region"])
        service_arns(client, cluster["arn"]).each_slice(10) do |arns|
          client.describe_services(cluster: cluster["arn"], services: arns).services.each(&block)
        end
      rescue Aws::Errors::ServiceError => e
        @progress.call("cluster #{cluster['arn']}: #{e.message}")
      end

      def service_arns(client, cluster)
        arns = []
        next_token = nil
        loop do
          page = client.list_services(**{ cluster: cluster, next_token: next_token }.compact)
          arns.concat(page.service_arns)
          next_token = page.next_token
          break unless next_token
        end
        arns
      end
    end
  end
end
