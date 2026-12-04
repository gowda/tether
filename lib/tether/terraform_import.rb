# frozen_string_literal: true

module Tether
  # Turns discovered resources into Terraform import blocks. Terraform then
  # writes the matching resource blocks itself:
  #
  #   terraform plan -generate-config-out=generated.tf
  #
  # A resource type without a known import id is listed as unsupported.
  class TerraformImport
    Block = Struct.new(:arn, :terraform_type, :name, :import_id, keyword_init: true) do
      def to_hcl
        %(import {\n  to = #{terraform_type}.#{name}\n  id = #{import_id.inspect}\n}\n)
      end
    end

    TYPES = {
      "acm:certificate" => "aws_acm_certificate",
      "cloudfront:distribution" => "aws_cloudfront_distribution",
      "cloudwatch:alarm" => "aws_cloudwatch_metric_alarm",
      "dynamodb:table" => "aws_dynamodb_table",
      "ec2:security-group" => "aws_security_group",
      "ec2:subnet" => "aws_subnet",
      "ec2:vpc" => "aws_vpc",
      "ecr:repository" => "aws_ecr_repository",
      "ecs:cluster" => "aws_ecs_cluster",
      "ecs:service" => "aws_ecs_service",
      "ecs:task-definition" => "aws_ecs_task_definition",
      "elasticache:cluster" => "aws_elasticache_cluster",
      "elasticloadbalancing:loadbalancer/app" => "aws_lb",
      "elasticloadbalancing:targetgroup" => "aws_lb_target_group",
      "events:rule" => "aws_cloudwatch_event_rule",
      "iam:policy" => "aws_iam_policy",
      "iam:role" => "aws_iam_role",
      "kms:key" => "aws_kms_key",
      "lambda:function" => "aws_lambda_function",
      "logs:log-group" => "aws_cloudwatch_log_group",
      "rds:db" => "aws_db_instance",
      "route53:hostedzone" => "aws_route53_zone",
      "s3:bucket" => "aws_s3_bucket",
      "secretsmanager:secret" => "aws_secretsmanager_secret",
      "sns:topic" => "aws_sns_topic",
      "sqs:queue" => "aws_sqs_queue"
    }.freeze

    # Resource types whose import id is the ARN itself.
    ARN_IDS = %w[
      acm:certificate ecs:task-definition elasticloadbalancing:loadbalancer/app elasticloadbalancing:targetgroup
      iam:policy secretsmanager:secret sns:topic
    ].freeze

    RESOURCE_PREFIXES = {
      "ecr:repository" => "repository/", "events:rule" => "rule/", "ecs:service" => "service/"
    }.freeze

    def self.supported?(resource_type)
      TYPES.key?(resource_type)
    end

    def initialize
      @names = Hash.new { |types, type| types[type] = Set.new }
    end

    # Returns a Block, or nil when the type is unsupported.
    def block(resource)
      type = resource["resource_type"]
      return nil unless self.class.supported?(type)

      Block.new(arn: resource["arn"], terraform_type: TYPES.fetch(type),
                name: unique_name(TYPES.fetch(type), label(resource)), import_id: import_id(resource))
    end

    private

    def import_id(resource)
      arn = resource["arn"]
      type = resource["resource_type"]
      return arn if ARN_IDS.include?(type)
      return sqs_url(arn) if type == "sqs:queue"
      return arn.split(":log-group:").last.delete_suffix(":*") if type == "logs:log-group"

      prefix = RESOURCE_PREFIXES[type]
      return arn.split(":", 6).last.delete_prefix(prefix) if prefix
      return arn.split(":alarm:").last if type == "cloudwatch:alarm"

      arn.split(%r{[:/]}).last
    end

    def sqs_url(arn)
      _, _, _, region, account, name = arn.split(":", 6)
      "https://sqs.#{region}.amazonaws.com/#{account}/#{name}"
    end

    # A Terraform name from the Name tag, else from the last part of the ARN.
    def label(resource)
      raw = resource.dig("tags", "Name") || resource["arn"].split(%r{[:/]}).last
      name = raw.downcase.gsub(/[^a-z0-9_]+/, "_").gsub(/\A_+|_+\z/, "")
      name.match?(/\A[a-z_]/) ? name : "r_#{name}"
    end

    def unique_name(type, name)
      used = @names[type]
      return name if used.add?(name)

      2.step do |number|
        candidate = "#{name}_#{number}"
        return candidate if used.add?(candidate)
      end
    end
  end
end
