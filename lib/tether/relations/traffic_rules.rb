# frozen_string_literal: true

module Tether
  class Relations
    # Load balancers, their listeners and rules, CloudFront distributions and
    # alarms: what they belong to, and where traffic goes.
    module TrafficRules
      ALARM_DIMENSIONS = {
        "LoadBalancer" => ->(value, _all, at) { "arn:aws:elasticloadbalancing:#{at}:loadbalancer/#{value}" },
        "TargetGroup" => ->(value, _all, at) { "arn:aws:elasticloadbalancing:#{at}:#{value}" },
        "FunctionName" => ->(value, _all, at) { "arn:aws:lambda:#{at}:function:#{value}" },
        "QueueName" => ->(value, _all, at) { "arn:aws:sqs:#{at}:#{value}" },
        "DBInstanceIdentifier" => ->(value, _all, at) { "arn:aws:rds:#{at}:db:#{value}" },
        "ServiceName" => lambda { |value, all, at|
          "arn:aws:ecs:#{at}:service/#{all['ClusterName']}/#{value}" if all["ClusterName"]
        }
      }.freeze

      private

      def alarm(alarm)
        dimensions = alarm.dig("details", "dimensions") || {}
        at = location(alarm)
        target = dimensions.filter_map { |name, value| ALARM_DIMENSIONS[name]&.call(value, dimensions, at) }
                           .find { |arn| @by_arn.key?(arn) }
        target ||= distribution_by_id(dimensions["DistributionId"])
        own(target, alarm["arn"])
      end

      def distribution(distribution)
        ids = Array(distribution.dig("details", "origin_access"))
        @rows.each do |row|
          next unless row["arn"].match?(%r{:origin-access-(control|identity)/})

          own(distribution["arn"], row["arn"]) if ids.include?(row["arn"].split("/").last)
        end
      end

      def distribution_by_id(id)
        of_type("cloudfront:distribution").find { |d| d["arn"].end_with?("/#{id}") }&.dig("arn") if id
      end

      # Listeners belong to their load balancer, rules to their listener.
      def load_balancer_part(row)
        arn = row["arn"]
        if arn.include?(":listener-rule/")
          own(arn.sub(":listener-rule/", ":listener/").sub(%r{/[^/]+\z}, ""), arn)
        elsif arn.include?(":listener/")
          own(arn.sub(":listener/", ":loadbalancer/").sub(%r{/[^/]+\z}, ""), arn)
        end
      end

      # A load balancer reaches what its target groups lead to: the service
      # that owns the group, or the group itself when no service does.
      def load_balancer_traffic
        rules = of_type("elasticloadbalancing:listener-rule/app")
        of_type("elasticloadbalancing:targetgroup").each do |group|
          target = @owner[group["arn"]] || group["arn"]
          Array(group.dig("details", "load_balancers")).each do |lb|
            routes = rules.select { |r| r.dig("details", "forward_to") == group["arn"] && r["arn"].include?(lb_id(lb)) }
            connect(lb, target, route_note(routes))
          end
        end
      end

      def route_note(rules)
        notes = rules.map do |rule|
          details = rule["details"]
          [Array(details["hosts"]).join(", "), Array(details["paths"]).join(", ")].reject(&:empty?).join(" ")
        end
        notes.reject(&:empty?).uniq.join("; ").then { |note| note.empty? ? nil : note }
      end

      # arn:...:loadbalancer/app/shop-alb/0123 -> app/shop-alb/0123
      def lb_id(arn)
        arn.split(":loadbalancer/").last
      end
    end
  end
end
