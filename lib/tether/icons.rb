# frozen_string_literal: true

require "base64"

module Tether
  # AWS Architecture Icons for resource types and services. The view embeds
  # only the icons it uses, once each, as CSS classes.
  module Icons
    DIR = File.join(__dir__, "icons")

    TYPES = {
      "aws_lb" => "alb", "aws_lb_listener" => "alb", "aws_lb_listener_rule" => "alb", "aws_lb_target_group" => "alb",
      "aws_route53_record" => "hosted-zone", "aws_route53_health_check" => "readiness-check",
      "aws_security_group" => "acl", "aws_ecs_service" => "ecs-service", "aws_ecs_task_definition" => "ecs-task",
      "aws_appautoscaling_target" => "autoscaling", "aws_service_discovery_service" => "cloud-map-service",
      "aws_iam_role" => "iam-role", "aws_iam_service_linked_role" => "iam-role",
      "aws_iam_role_policy" => "iam-permissions", "aws_iam_role_policy_attachment" => "iam-permissions",
      "aws_sns_topic_policy" => "iam-permissions", "aws_sqs_queue_policy" => "iam-permissions",
      "aws_sqs_queue_redrive_policy" => "sqs-queue", "aws_ecr_repository" => "ecr-registry",
      "aws_cloudwatch_log_group" => "logs", "aws_cloudwatch_log_metric_filter" => "metrics",
      "aws_cloudwatch_metric_alarm" => "alarm", "aws_cloudwatch_event_rule" => "eventbridge-rule",
      "aws_cloudwatch_event_target" => "eventbridge-event", "aws_sesv2_configuration_set" => "ses-email",
      "aws_sesv2_configuration_set_event_destination" => "ses-email", "aws_sns_topic" => "sns-topic",
      "aws_sns_topic_subscription" => "sns-notification", "aws_sqs_queue" => "sqs-queue"
    }.freeze

    module_function

    # The CSS class for a Terraform type, or nil when there is no icon.
    def for_type(type)
      name = TYPES[type]
      name && "icon i-#{name}"
    end

    # The CSS class for a service named in an ARN, such as sqs.
    def for_service(service)
      File.exist?(File.join(DIR, "services", "#{service}.svg")) ? "icon i-svc-#{service}" : nil
    end

    # CSS rules for the icon classes that appear in html.
    def css(html)
      html.scan(/\bi-(svc-)?([a-z0-9-]+)/).uniq.filter_map do |service, name|
        path = service ? File.join(DIR, "services", "#{name}.svg") : File.join(DIR, "#{name}.svg")
        next unless File.exist?(path)

        data = Base64.strict_encode64(File.binread(path))
        %(.i-#{service}#{name} { background-image: url("data:image/svg+xml;base64,#{data}"); })
      end.join("\n")
    end
  end
end
