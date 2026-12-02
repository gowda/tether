# frozen_string_literal: true

require "json"

module Tether
  class Topology
    # How resources lead to one another, in the direction traffic and events
    # flow: a load balancer to its listener, a listener to a target group, a
    # target group to the ECS service it feeds, and so on.
    #
    # Each relation reads references from the attributes of one side (from:
    # :parent or :child) and matches them against the identifiers of the
    # other side. A reference that matches nothing becomes a placeholder when
    # the relation allows it, such as a topic another repository owns.
    Relation = Struct.new(:parent, :child, :label, :from, :refs, :placeholder, keyword_init: true)

    module Relations
      module_function

      def containers(attributes)
        JSON.parse(attributes["container_definitions"].to_s)
      rescue JSON::ParserError
        []
      end

      def dig_all(list, *keys)
        Array(list).flat_map do |entry|
          value = entry.is_a?(Hash) ? entry[keys.first] : nil
          keys.size == 1 ? Array(value) : dig_all(value, *keys.drop(1))
        end
      end

      def dead_letter(attributes)
        JSON.parse(attributes["redrive_policy"].to_s)["deadLetterTargetArn"]
      rescue JSON::ParserError
        nil
      end

      def rel(parent, child, label, from, placeholder: false, &refs)
        Relation.new(parent: parent, child: child, label: label, from: from, refs: refs, placeholder: placeholder)
      end

      ALL = [
        rel("aws_lb", "aws_lb_listener", "listener", :child) { |a| [a["load_balancer_arn"]] },
        rel("aws_lb", "aws_route53_record", "DNS name", :child) do |a|
          Array(a["records"]) + dig_all(a["alias"], "name")
        end,
        rel("aws_lb", "aws_security_group", "security group", :parent, placeholder: true) do |a|
          a["security_groups"]
        end,
        rel("aws_route53_record", "aws_route53_health_check", "health check", :child) { |a| [a["fqdn"]] },
        rel("aws_route53_health_check", "aws_cloudwatch_metric_alarm", "alarm", :child) do |a|
          [a.dig("dimensions", "HealthCheckId")]
        end,
        rel("aws_lb_listener", "aws_lb_listener_rule", "rule", :child) { |a| [a["listener_arn"]] },
        rel("aws_lb_target_group", "aws_ecs_service", "sends traffic to", :child) do |a|
          dig_all(a["load_balancer"], "target_group_arn")
        end,
        rel("aws_ecs_service", "aws_security_group", "security group", :parent, placeholder: true) do |a|
          dig_all(a["network_configuration"], "security_groups")
        end,
        rel("aws_ecs_service", "aws_ecs_task_definition", "runs", :parent) { |a| [a["task_definition"]] },
        rel("aws_ecs_service", "aws_service_discovery_service", "service discovery", :parent) do |a|
          dig_all(a["service_registries"], "registry_arn")
        end,
        rel("aws_ecs_service", "aws_appautoscaling_target", "autoscaling", :child) { |a| [a["resource_id"]] },
        rel("aws_ecs_task_definition", "aws_iam_role", "task role", :parent) { |a| [a["task_role_arn"]] },
        rel("aws_ecs_task_definition", "aws_iam_role", "execution role", :parent) { |a| [a["execution_role_arn"]] },
        rel("aws_ecs_task_definition", "aws_ecr_repository", "image", :parent) do |a|
          containers(a).map { |c| c["image"].to_s.sub(%r{[@:][^/]*\z}, "") }
        end,
        rel("aws_ecs_task_definition", "aws_cloudwatch_log_group", "logs", :parent) do |a|
          containers(a).map { |c| c.dig("logConfiguration", "options", "awslogs-group") }
        end,
        rel("aws_iam_role", "aws_iam_role_policy", "inline policy", :child) { |a| [a["role"]] },
        rel("aws_iam_role", "aws_iam_role_policy_attachment", "managed policy", :child) { |a| [a["role"]] },
        rel("aws_cloudwatch_log_group", "aws_cloudwatch_log_metric_filter", "metric filter", :child) do |a|
          [a["log_group_name"]]
        end,
        rel("aws_cloudwatch_log_metric_filter", "aws_cloudwatch_metric_alarm", "alarm", :child) do |a|
          ["metric:#{a['namespace']}/#{a['metric_name']}"]
        end,
        rel("aws_cloudwatch_metric_alarm", "aws_sns_topic", "notifies", :parent, placeholder: true) do |a|
          Array(a["alarm_actions"]).grep(/\Aarn:aws:sns:/)
        end,
        rel("aws_cloudwatch_event_rule", "aws_cloudwatch_event_target", "target", :child) { |a| [a["rule"]] },
        rel("aws_cloudwatch_event_target", "aws_sns_topic", "sends to", :parent) { |a| [a["arn"]] },
        rel("aws_cloudwatch_event_target", "aws_sqs_queue", "sends to", :parent) { |a| [a["arn"]] },
        rel("aws_sesv2_configuration_set", "aws_sesv2_configuration_set_event_destination", "event destination",
            :child) { |a| [a["configuration_set_name"]] },
        rel("aws_sesv2_configuration_set_event_destination", "aws_sns_topic", "sends to", :parent) do |a|
          dig_all(a["event_destination"], "sns_destination", "topic_arn")
        end,
        rel("aws_sns_topic", "aws_sns_topic_subscription", "subscription", :child, placeholder: true) do |a|
          [a["topic_arn"]]
        end,
        rel("aws_sns_topic", "aws_sns_topic_policy", "policy", :child) { |a| [a["arn"]] },
        rel("aws_sns_topic_subscription", "aws_sqs_queue", "delivers to", :parent, placeholder: true) do |a|
          a["protocol"] == "sqs" ? [a["endpoint"]] : []
        end,
        rel("aws_sqs_queue", "aws_sqs_queue_policy", "policy", :child) { |a| [a["queue_url"]] },
        rel("aws_sqs_queue", "aws_sqs_queue_redrive_policy", "redrive policy", :child) { |a| [a["queue_url"]] },
        rel("aws_sqs_queue", "aws_sqs_queue", "dead-letter queue", :parent, placeholder: true) do |a|
          [dead_letter(a)]
        end
      ].freeze
    end
  end
end
