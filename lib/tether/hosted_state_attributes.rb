# frozen_string_literal: true

require "json"
require "uri"

module Tether
  module HostedStateAttributes
    SCALARS = %w[
      arn id name alarm_name configuration_set_name protocol port policy_arn family revision
      fqdn resource_id load_balancer_type dns_name priority launch_type desired_count
      cpu memory min_capacity max_capacity type resource_path description retention_in_days
      metric_name namespace comparison_operator threshold cluster role listener_arn load_balancer_arn
      task_definition task_role_arn execution_role_arn log_group_name rule topic_arn queue_url schedule_expression
    ].freeze

    ACTIONS = [{ "type" => true, "target_group_arn" => true,
                 "forward" => [{ "target_group" => [{ "arn" => true }] }],
                 "redirect" => [{ "host" => true, "status_code" => true }],
                 "fixed_response" => [{ "status_code" => true }] }].freeze

    OBJECTS = {
      "dimensions" => { "HealthCheckId" => true },
      "health_check" => [{ "path" => true }],
      "alias" => [{ "name" => true }],
      "load_balancer" => [{ "target_group_arn" => true }],
      "network_configuration" => [{ "security_groups" => [true] }],
      "service_registries" => [{ "registry_arn" => true }],
      "event_destination" => [{ "sns_destination" => [{ "topic_arn" => true }] }],
      "metric_transformation" => [{ "namespace" => true, "name" => true }],
      "action" => ACTIONS,
      "default_action" => ACTIONS,
      "condition" => [{ "host_header" => [{ "values" => [true] }],
                        "http_request_method" => [{ "values" => [true] }],
                        "path_pattern" => [{ "values" => [true] }] }],
      "alarm_actions" => [true], "security_groups" => [true], "records" => [true]
    }.freeze

    DOCUMENTS = {
      "policy" => { "Statement" => [{ "Effect" => true, "Action" => [true], "Resource" => [true] }] },
      "redrive_policy" => { "deadLetterTargetArn" => true },
      "event_pattern" => { "source" => [true], "detail-type" => [true] },
      "container_definitions" => [
        { "image" => true, "logConfiguration" => { "options" => { "awslogs-group" => true } } }
      ]
    }.freeze

    module_function

    def project(attributes, type: nil)
      plain = select(attributes, SCALARS.to_h { |key| [key, true] }.merge(OBJECTS))
      DOCUMENTS.each do |key, shape|
        next unless attributes[key].is_a?(String)

        parsed = parse(attributes[key])
        plain[key] = select(parsed, shape).to_json if parsed
      end
      plain.merge(identities(type, attributes))
    end

    def identities(type, attributes)
      case type
      when "aws_sns_topic_subscription"
        { "endpoint" => subscription_identity(attributes["protocol"], attributes["endpoint"]) }.compact
      when "aws_ecr_repository"
        { "repository_url" => ecr_identity(attributes["repository_url"], attributes["arn"]) }.compact
      else {}
      end
    end

    ECR_NAME = %r{[a-z0-9]+(?:[._/-][a-z0-9]+)*}
    ECR_URL = %r{\A(?:\d{12}\.dkr\.ecr\.[a-z0-9-]+\.amazonaws\.com(?:\.cn)?|public\.ecr\.aws)/#{ECR_NAME}\z}
    ECR_ARN = %r{\Aarn:(aws|aws-us-gov|aws-cn):ecr:([a-z0-9-]+):(\d{12}):repository/(#{ECR_NAME})\z}

    def ecr_identity(url, arn)
      return url if ECR_URL.match?(url.to_s)

      match = ECR_ARN.match(arn.to_s)
      return unless match

      partition, region, account, name = match.captures
      "#{account}.dkr.ecr.#{region}.amazonaws.com#{'.cn' if partition == 'aws-cn'}/#{name}"
    end

    def subscription_identity(protocol, endpoint)
      return unless endpoint.is_a?(String)

      case protocol
      when "http", "https" then subscriber_origin(protocol, endpoint)
      when "sqs", "lambda", "application", "firehose"
        endpoint if endpoint.match?(%r{\Aarn:[a-z0-9-]+:[a-z0-9-]+:[a-z0-9-]*:\d{12}:[\w:/.+=@-]+\z})
      end
    end

    def subscriber_origin(protocol, endpoint)
      uri = URI.parse(endpoint)
      return unless uri.is_a?(URI::HTTP) && uri.scheme == protocol && uri.host

      "#{uri.scheme}://#{uri.host}#{":#{uri.port}" if uri.port != uri.default_port}"
    rescue URI::Error
      nil
    end

    def select(value, shape)
      case shape
      when Hash then select_object(value, shape)
      when Array then (value.is_a?(Array) ? value : [value]).filter_map { |entry| select(entry, shape.first) }
      else scalar(value)
      end
    end

    def select_object(value, shape)
      return {} unless value.is_a?(Hash)

      shape.each_with_object({}) do |(key, child), result|
        result[key] = select(value[key], child) if value.key?(key)
      end
    end

    def scalar(value)
      value if [String, Numeric, TrueClass, FalseClass].any? { |type| value.is_a?(type) }
    end

    def parse(value)
      JSON.parse(value)
    rescue JSON::ParserError
      nil
    end
  end
end
