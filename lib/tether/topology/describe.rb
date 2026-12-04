# frozen_string_literal: true

require_relative "describe/details"

module Tether
  class Topology
    # Words for each node: what kind of thing it is, its name, and the one or
    # two facts that say what it does.
    module Describe
      include Details

      KINDS = {
        "aws_lb" => "Load balancer", "aws_lb_listener" => "Listener", "aws_lb_listener_rule" => "Listener rule",
        "aws_lb_target_group" => "Target group", "aws_route53_record" => "DNS record",
        "aws_route53_health_check" => "Health check", "aws_security_group" => "Security group",
        "aws_ecs_service" => "ECS service", "aws_ecs_task_definition" => "Task definition",
        "aws_appautoscaling_target" => "Autoscaling", "aws_service_discovery_service" => "Service discovery",
        "aws_iam_role" => "IAM role", "aws_iam_role_policy" => "Inline policy",
        "aws_iam_role_policy_attachment" => "Managed policy", "aws_iam_service_linked_role" => "Service-linked role",
        "aws_ecr_repository" => "ECR repository", "aws_cloudwatch_log_group" => "Log group",
        "aws_cloudwatch_log_metric_filter" => "Metric filter", "aws_cloudwatch_metric_alarm" => "Alarm",
        "aws_cloudwatch_event_rule" => "EventBridge rule", "aws_cloudwatch_event_target" => "EventBridge target",
        "aws_sesv2_configuration_set" => "SES configuration set",
        "aws_sesv2_configuration_set_event_destination" => "SES event destination",
        "aws_sns_topic" => "SNS topic", "aws_sns_topic_policy" => "Topic policy",
        "aws_sns_topic_subscription" => "Subscription", "aws_sqs_queue" => "SQS queue",
        "aws_sqs_queue_policy" => "Queue policy", "aws_sqs_queue_redrive_policy" => "Redrive policy"
      }.freeze

      def kind(node)
        KINDS.fetch(node.type) { node.type.delete_prefix("aws_").tr("_", " ").capitalize }
      end

      NAMES = {
        "aws_lb_listener" => :listener_name,
        "aws_lb_listener_rule" => :route,
        "aws_iam_role_policy_attachment" => :policy_name,
        "aws_ecs_task_definition" => :task_definition_name,
        "aws_sns_topic_subscription" => :subscription_name_text,
        "aws_route53_record" => :dns_name,
        "aws_route53_health_check" => :dns_name,
        "aws_appautoscaling_target" => :scaling_name
      }.freeze

      def name(node)
        a = node.attributes
        namer = NAMES[node.type]
        return send(namer, node) if namer

        a["name"] || a["alarm_name"] || a["configuration_set_name"] || (a["arn"] || a["id"]).to_s.split(%r{[:/]}).last
      end

      def details(node)
        describer = Details::DETAILS[node.type]
        texts = describer ? Array(send(describer, node.attributes)) : []
        texts.compact.reject { |text| text.to_s.strip.empty? || text.strip == "·" }
      end

      def route(node)
        Describe.route(node)
      end

      # What a listener rule matches, in the order a reader thinks of it:
      # host, method, path.
      def self.route(node)
        conditions = Array(node.attributes["condition"])
        hosts = Relations.dig_all(conditions, "host_header", "values")
        methods = Relations.dig_all(conditions, "http_request_method", "values")
        paths = Relations.dig_all(conditions, "path_pattern", "values")
        [hosts.join(", "), methods.join("|"), paths.join(", ")].reject(&:empty?).join(" ")
      end

      def self.rule_action(attributes)
        action = Array(attributes["action"]).first || {}
        case action["type"]
        when "redirect"
          target = Array(action["redirect"]).first || {}
          "redirects to #{target['host']} (#{target['status_code']})"
        when "fixed-response"
          response = Array(action["fixed_response"]).first || {}
          "answers #{response['status_code']} itself"
        else action["type"]
        end
      end

      def self.alarm_text(attributes)
        name = attributes["metric_name"].to_s
        metric = name.empty? ? "query" : "#{attributes['namespace']} #{name}"
        "#{metric} #{attributes['comparison_operator']} #{attributes['threshold']}"
      end

      def self.event_pattern(json)
        pattern = JSON.parse(json.to_s)
        [Array(pattern["source"]).join(", "), Array(pattern["detail-type"]).join(", ")].reject(&:empty?).join(": ")
      rescue JSON::ParserError
        json
      end

      private

      def listener_name(node)
        a = node.attributes
        "#{a['protocol']} :#{a['port']}".strip
      end

      def policy_name(node)
        node.attributes["policy_arn"].to_s.split("/").last
      end

      def task_definition_name(node)
        a = node.attributes
        "#{a['family']}:#{a['revision']}"
      end

      def subscription_name_text(node)
        a = node.attributes
        "#{a['protocol']} #{a['endpoint'].to_s.sub(/\Aarn:.*:/, '')}"
      end

      def dns_name(node) = node.attributes["fqdn"]
      def scaling_name(node) = node.attributes["resource_id"]
    end
  end
end
