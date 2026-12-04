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

      def rel(parent, child, label, from, **)
        Relation.new(parent: parent, child: child, label: label, from: from, placeholder: false, **)
      end

      def load_balancer_arn(attributes) = [attributes["load_balancer_arn"]]
      def record_targets(attributes) = Array(attributes["records"]) + dig_all(attributes["alias"], "name")
      def security_groups(attributes) = attributes["security_groups"]
      def fqdn(attributes) = [attributes["fqdn"]]
      def health_check_id(attributes) = [attributes.dig("dimensions", "HealthCheckId")]
      def listener_arn(attributes) = [attributes["listener_arn"]]
      def service_target_groups(attributes) = dig_all(attributes["load_balancer"], "target_group_arn")
      def service_security_groups(attributes) = dig_all(attributes["network_configuration"], "security_groups")
      def task_definition(attributes) = [attributes["task_definition"]]
      def service_registries(attributes) = dig_all(attributes["service_registries"], "registry_arn")
      def resource_id(attributes) = [attributes["resource_id"]]
      def task_role_arn(attributes) = [attributes["task_role_arn"]]
      def execution_role_arn(attributes) = [attributes["execution_role_arn"]]
      def image_names(attributes) = containers(attributes).map { |c| c["image"].to_s.sub(%r{[@:][^/]*\z}, "") }

      def log_groups(attributes)
        containers(attributes).map { |container| container.dig("logConfiguration", "options", "awslogs-group") }
      end

      def role(attributes) = [attributes["role"]]
      def log_group_name(attributes) = [attributes["log_group_name"]]
      def metric_name(attributes) = ["metric:#{attributes['namespace']}/#{attributes['metric_name']}"]
      def alarm_topics(attributes) = Array(attributes["alarm_actions"]).grep(/\Aarn:aws:sns:/)
      def rule_name(attributes) = [attributes["rule"]]
      def arn(attributes) = [attributes["arn"]]
      def configuration_set_name(attributes) = [attributes["configuration_set_name"]]
      def ses_topic_arns(attributes) = dig_all(attributes["event_destination"], "sns_destination", "topic_arn")
      def topic_arn(attributes) = [attributes["topic_arn"]]
      def queue_endpoint(attributes) = attributes["protocol"] == "sqs" ? [attributes["endpoint"]] : []
      def queue_url(attributes) = [attributes["queue_url"]]
      def dead_letter_arn(attributes) = [dead_letter(attributes)]

      ALL = [
        rel("aws_lb", "aws_lb_listener", "listener", :child, refs: :load_balancer_arn),
        rel("aws_lb", "aws_route53_record", "DNS name", :child, refs: :record_targets),
        rel("aws_lb", "aws_security_group", "security group", :parent, refs: :security_groups, placeholder: true),
        rel("aws_route53_record", "aws_route53_health_check", "health check", :child, refs: :fqdn),
        rel("aws_route53_health_check", "aws_cloudwatch_metric_alarm", "alarm", :child, refs: :health_check_id),
        rel("aws_lb_listener", "aws_lb_listener_rule", "rule", :child, refs: :listener_arn),
        rel("aws_lb_target_group", "aws_ecs_service", "sends traffic to", :child, refs: :service_target_groups),
        rel("aws_ecs_service", "aws_security_group", "security group", :parent,
            refs: :service_security_groups, placeholder: true),
        rel("aws_ecs_service", "aws_ecs_task_definition", "runs", :parent, refs: :task_definition),
        rel("aws_ecs_service", "aws_service_discovery_service", "service discovery", :parent,
            refs: :service_registries),
        rel("aws_ecs_service", "aws_appautoscaling_target", "autoscaling", :child, refs: :resource_id),
        rel("aws_ecs_task_definition", "aws_iam_role", "task role", :parent, refs: :task_role_arn),
        rel("aws_ecs_task_definition", "aws_iam_role", "execution role", :parent, refs: :execution_role_arn),
        rel("aws_ecs_task_definition", "aws_ecr_repository", "image", :parent, refs: :image_names),
        rel("aws_ecs_task_definition", "aws_cloudwatch_log_group", "logs", :parent, refs: :log_groups),
        rel("aws_iam_role", "aws_iam_role_policy", "inline policy", :child, refs: :role),
        rel("aws_iam_role", "aws_iam_role_policy_attachment", "managed policy", :child, refs: :role),
        rel("aws_cloudwatch_log_group", "aws_cloudwatch_log_metric_filter", "metric filter", :child,
            refs: :log_group_name),
        rel("aws_cloudwatch_log_metric_filter", "aws_cloudwatch_metric_alarm", "alarm", :child, refs: :metric_name),
        rel("aws_cloudwatch_metric_alarm", "aws_sns_topic", "notifies", :parent,
            refs: :alarm_topics, placeholder: true),
        rel("aws_cloudwatch_event_rule", "aws_cloudwatch_event_target", "target", :child, refs: :rule_name),
        rel("aws_cloudwatch_event_target", "aws_sns_topic", "sends to", :parent, refs: :arn),
        rel("aws_cloudwatch_event_target", "aws_sqs_queue", "sends to", :parent, refs: :arn),
        rel("aws_sesv2_configuration_set", "aws_sesv2_configuration_set_event_destination", "event destination",
            :child, refs: :configuration_set_name),
        rel("aws_sesv2_configuration_set_event_destination", "aws_sns_topic", "sends to", :parent,
            refs: :ses_topic_arns),
        rel("aws_sns_topic", "aws_sns_topic_subscription", "subscription", :child, refs: :topic_arn, placeholder: true),
        rel("aws_sns_topic", "aws_sns_topic_policy", "policy", :child, refs: :arn),
        rel("aws_sns_topic_subscription", "aws_sqs_queue", "delivers to", :parent,
            refs: :queue_endpoint, placeholder: true),
        rel("aws_sqs_queue", "aws_sqs_queue_policy", "policy", :child, refs: :queue_url),
        rel("aws_sqs_queue", "aws_sqs_queue_redrive_policy", "redrive policy", :child, refs: :queue_url),
        rel("aws_sqs_queue", "aws_sqs_queue", "dead-letter queue", :parent, refs: :dead_letter_arn, placeholder: true)
      ].freeze
    end
  end
end
