# frozen_string_literal: true

module Tether
  class Topology
    module Describe
      module Details
        DETAILS = {
          "aws_lb" => :balancer_details,
          "aws_lb_target_group" => :target_group_details,
          "aws_lb_listener_rule" => :rule_details,
          "aws_ecs_service" => :service_details,
          "aws_ecs_task_definition" => :task_definition_details,
          "aws_appautoscaling_target" => :scaling_details,
          "aws_cloudwatch_metric_alarm" => :alarm_details,
          "aws_cloudwatch_event_rule" => :event_details,
          "aws_route53_health_check" => :health_check_details,
          "aws_security_group" => :security_group_details,
          "aws_cloudwatch_log_group" => :log_group_details
        }.freeze

        private

        def balancer_details(attributes) = "#{attributes['load_balancer_type']} · #{attributes['dns_name']}"

        def target_group_details(attributes)
          check = Array(attributes["health_check"]).first || {}
          "#{attributes['protocol']} :#{attributes['port']} · health check #{check['path']}"
        end

        def rule_details(attributes) = [Describe.rule_action(attributes), "priority #{attributes['priority']}"]
        def service_details(attributes) = "#{attributes['launch_type']} · #{attributes['desired_count']} desired"
        def task_definition_details(attributes) = "#{attributes['cpu']} CPU · #{attributes['memory']} MB"
        def scaling_details(attributes) = "#{attributes['min_capacity']} to #{attributes['max_capacity']} tasks"
        def alarm_details(attributes) = Describe.alarm_text(attributes)
        def event_details(attributes) = Describe.event_pattern(attributes["event_pattern"])
        def health_check_details(attributes) = "#{attributes['type']} #{attributes['resource_path']}"
        def security_group_details(attributes) = attributes["description"]

        def log_group_details(attributes)
          days = attributes["retention_in_days"]
          "kept #{days} days" if days
        end
      end
    end
  end
end
