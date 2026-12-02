# frozen_string_literal: true

RSpec.describe Tether::Labeler do
  subject(:labeler) { described_class.new }

  def resource(arn, type, tags = {})
    { "arn" => arn, "resource_type" => type, "tags" => tags }
  end

  it "hides resources that AWS creates for other resources, with the reason" do
    {
      resource("arn:aws:ec2:us-east-1:1:network-interface/eni-1", "ec2:network-interface") => "network interface",
      resource("arn:aws:logs:us-east-1:1:log-group:/aws/lambda/shop-worker", "logs:log-group") => "log group",
      resource("arn:aws:iam::1:role/aws-service-role/ecs.amazonaws.com/AWSServiceRoleForECS", "iam:role") =>
        "service-linked",
      resource("arn:aws:iam::1:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_Admin_1", "iam:role") =>
        "Identity Center",
      resource("arn:aws:cloudwatch:us-east-1:1:alarm:TargetTracking-service/shop-AlarmHigh", "cloudwatch:alarm") =>
        "scaling policy",
      resource("arn:aws:config:us-east-1:1:config-rule/aws-service-rule/securityhub.amazonaws.com/config-rule-1",
               "config:config-rule") => "Config rule",
      resource("arn:aws:lambda:us-east-1:1:function:shop-worker:3", "lambda:function/version") => "version",
      resource("arn:aws:rds:us-east-1:1:snapshot:rds:shop-2026-11-28-09-43", "rds:snapshot") => "automated",
      resource("arn:aws:ec2:us-east-1:1:snapshot/snap-1", "ec2:snapshot", "aws:dlm:lifecycle-policy-id" => "p") =>
        "lifecycle policy",
      resource("arn:aws:ec2:us-east-1:1:instance/i-1", "ec2:instance", "aws:autoscaling:groupName" => "asg") =>
        "Auto Scaling"
    }.each do |r, reason|
      label = labeler.label(r)
      expect(label.kind).to eq(:dependency), r["arn"]
      expect(label.reason).to include(reason)
    end
  end

  it "hides untagged account furniture" do
    expect(labeler.label(resource("arn:aws:ec2:us-east-1:1:vpc/vpc-1", "ec2:vpc")).kind).to eq(:default)
  end

  it "keeps a manual snapshot and a tagged network resource" do
    expect(labeler.label(resource("arn:aws:rds:us-east-1:1:snapshot:shop-before-upgrade", "rds:snapshot")).kind)
      .to eq(:orphan)
    expect(labeler.label(resource("arn:aws:ec2:us-east-1:1:vpc/vpc-2", "ec2:vpc", "Name" => "legacy")).kind)
      .to eq(:orphan)
  end
end
