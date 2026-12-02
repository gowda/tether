# frozen_string_literal: true

module Tether
  # Decides which resources the view hides because AWS, or an AWS service
  # acting for you, created them. Each hidden resource carries the reason.
  #
  # - dependency: created by AWS on behalf of another resource, such as a
  #   network interface, a function version or an automated snapshot
  # - default: account furniture such as the default VPC, which is untagged
  # - orphan: anything else; the catalog decides where it goes
  class Labeler
    Label = Struct.new(:kind, :reason, keyword_init: true)

    DEFAULT_TYPES = %w[
      ec2:vpc ec2:subnet ec2:security-group ec2:route-table ec2:network-acl
      ec2:internet-gateway ec2:dhcp-options
    ].freeze

    # Whole resource types that only exist as part of something else.
    DEPENDENCY_TYPES = {
      "ec2:network-interface" => "network interface attached by a service",
      "ec2:security-group-rule" => "rule inside a security group",
      "lambda:function/version" => "published version of a function",
      "ecs:task" => "running task started by ECS; shown on its service's card"
    }.freeze

    # ARN patterns of resources that an AWS service created and owns.
    DEPENDENCY_ARNS = [
      [%r{:log-group:/aws/}, "log group created by an AWS service"],
      [%r{:role/aws-service-role/}, "service-linked role"],
      [%r{:role/aws-reserved/}, "role created by IAM Identity Center"],
      [/:alarm:TargetTracking-/, "alarm created by a scaling policy"],
      [%r{:config-rule/aws-service-rule/}, "Config rule created by an AWS service"],
      [/:snapshot:rds:/, "automated RDS snapshot"],
      [%r{:stack/StackSet-AWSControlTower}, "stack created by Control Tower"],
      [%r{:group/AppManager-CFN-}, "resource group created by Systems Manager"]
    ].freeze

    # Tags that AWS services put on what they create.
    DEPENDENCY_TAGS = {
      "aws:autoscaling:groupName" => "instance launched by an Auto Scaling group",
      "aws:dlm:lifecycle-policy-id" => "snapshot taken by a lifecycle policy"
    }.freeze

    def label(resource)
      reason = dependency_reason(resource)
      return Label.new(kind: :dependency, reason: reason) if reason
      return Label.new(kind: :default, reason: "default network resource without tags") if default?(resource)

      Label.new(kind: :orphan)
    end

    private

    def dependency_reason(resource)
      DEPENDENCY_TYPES[resource["resource_type"]] ||
        DEPENDENCY_ARNS.find { |pattern, _| resource["arn"].match?(pattern) }&.last ||
        DEPENDENCY_TAGS.find { |key, _| resource["tags"].key?(key) }&.last
    end

    def default?(resource)
      DEFAULT_TYPES.include?(resource["resource_type"]) && resource["tags"].empty?
    end
  end
end
