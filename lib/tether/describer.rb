# frozen_string_literal: true

module Tether
  # Says what a resource is for a person: a title, what kind of thing it is,
  # and one line about what it does. The ARN and IDs stay on the resource;
  # this only decides what a row shows.
  class Describer
    # related: what the resource uses, as { "Label" => [[name, arn or nil], ...] }.
    Description = Struct.new(:title, :kind, :summary, :related, keyword_init: true)

    # Resource names as AWS writes them in its consoles and documentation.
    KINDS = {
      "acm:certificate" => "Certificate", "cloudformation:stack" => "Stack",
      "cloudfront:distribution" => "Distribution", "cloudfront:origin-access-identity" => "Origin access identity",
      "cloudfront:origin-access-control" => "Origin access control",
      "cloudfront:response-headers-policy" => "Response headers policy", "cloudwatch:alarm" => "Alarm",
      "config:config-rule" => "Config rule", "dynamodb:table" => "Table",
      "ec2:network-interface" => "Network interface",
      "ec2:network-acl" => "Network ACL", "ec2:security-group" => "Security group",
      "ec2:security-group-rule" => "Security group rule", "ec2:snapshot" => "Snapshot", "ec2:subnet" => "Subnet",
      "ec2:vpc" => "VPC", "ec2:route-table" => "Route table", "ecr:repository" => "Repository",
      "ecs:cluster" => "Cluster", "ecs:service" => "Service", "ecs:task" => "Task",
      "ecs:task-definition" => "Task definition",
      "elasticloadbalancing:loadbalancer/app" => "Application Load Balancer",
      "elasticloadbalancing:loadbalancer/net" => "Network Load Balancer",
      "elasticloadbalancing:listener/app" => "Listener", "elasticloadbalancing:listener-rule/app" => "Listener rule",
      "elasticloadbalancing:targetgroup" => "Target group", "events:rule" => "Rule", "events:event-bus" => "Event bus",
      "iam:policy" => "Policy", "iam:role" => "Role", "iam:user" => "User", "iam:group" => "User group",
      "kms:key" => "KMS key", "lambda:function" => "Function", "lambda:function/version" => "Function version",
      "lambda:layer/version" => "Layer version", "logs:log-group" => "Log group", "rds:db" => "DB instance",
      "rds:cluster" => "DB cluster", "rds:snapshot" => "DB snapshot", "rds:pg" => "DB parameter group",
      "route53:hostedzone" => "Hosted zone", "route53:healthcheck" => "Health check", "s3:bucket" => "Bucket",
      "secretsmanager:secret" => "Secret", "servicediscovery:service" => "Service",
      "servicediscovery:namespace" => "Namespace", "ses:identity" => "Identity",
      "ses:configuration-set" => "Configuration set", "sns:topic" => "Topic", "sqs:queue" => "Queue",
      "ssm:parameter" => "Parameter", "ssm:association" => "Association",
      "application-signals:slo" => "Service level objective", "resource-groups:group" => "Resource group",
      "memorydb:parametergroup" => "Parameter group"
    }.freeze

    # The names AWS gives its services, by the code in an ARN.
    SERVICES = {
      "acm" => "AWS Certificate Manager", "amplify" => "AWS Amplify", "apigateway" => "Amazon API Gateway",
      "appconfig" => "AWS AppConfig", "application-autoscaling" => "Application Auto Scaling",
      "application-signals" => "CloudWatch Application Signals", "apprunner" => "AWS App Runner",
      "athena" => "Amazon Athena", "autoscaling" => "Amazon EC2 Auto Scaling", "bedrock" => "Amazon Bedrock",
      "budgets" => "AWS Budgets", "chime" => "Amazon Chime", "cloudformation" => "AWS CloudFormation",
      "cloudfront" => "Amazon CloudFront", "cloudtrail" => "AWS CloudTrail", "cloudwatch" => "Amazon CloudWatch",
      "codeconnections" => "AWS CodeConnections", "codestar-connections" => "AWS CodeStar Connections",
      "cognito-identity" => "Amazon Cognito identity pools", "cognito-idp" => "Amazon Cognito user pools",
      "config" => "AWS Config", "connect" => "Amazon Connect", "dlm" => "Amazon Data Lifecycle Manager",
      "dynamodb" => "Amazon DynamoDB", "ec2" => "Amazon EC2", "ecr" => "Amazon ECR", "ecs" => "Amazon ECS",
      "elasticache" => "Amazon ElastiCache", "elasticfilesystem" => "Amazon EFS",
      "elasticloadbalancing" => "Elastic Load Balancing", "events" => "Amazon EventBridge",
      "firehose" => "Amazon Data Firehose", "guardduty" => "Amazon GuardDuty", "iam" => "AWS IAM",
      "kms" => "AWS KMS", "lambda" => "AWS Lambda", "logs" => "Amazon CloudWatch Logs",
      "memorydb" => "Amazon MemoryDB", "mobiletargeting" => "Amazon Pinpoint",
      "profile" => "Amazon Connect Customer Profiles", "ram" => "AWS RAM", "rds" => "Amazon RDS",
      "resource-explorer-2" => "AWS Resource Explorer", "resource-groups" => "AWS Resource Groups",
      "route53" => "Amazon Route 53", "s3" => "Amazon S3", "scheduler" => "Amazon EventBridge Scheduler",
      "secretsmanager" => "AWS Secrets Manager", "servicediscovery" => "AWS Cloud Map", "ses" => "Amazon SES",
      "sns" => "Amazon SNS", "sqs" => "Amazon SQS", "ssm" => "AWS Systems Manager", "wisdom" => "Amazon Q in Connect",
      "xray" => "AWS X-Ray"
    }.freeze

    def self.service_name(code)
      SERVICES.fetch(code.to_s) { code.to_s }
    end

    def describe(resource_type:, arn:, details: {}, tags: {})
      name = tags.to_h["Name"] || Catalog.short_name(arn.to_s)
      title, summary, related = describe_type(resource_type.to_s, name, arn.to_s, details.to_h.transform_keys(&:to_s))
      Description.new(title: title || name, kind: kind(resource_type.to_s), summary: summary, related: related || {})
    end

    # "Amazon SQS · Queue". A type AWS names nowhere above reads as its own
    # words, such as origin-access-identity → Origin access identity.
    def kind(resource_type)
      service, resource = resource_type.split(":", 2)
      label = KINDS.fetch(resource_type) { resource.to_s.split("/").first.to_s.tr("-", " ").capitalize }
      [self.class.service_name(service), label].reject(&:empty?).join(" · ")
    end

    private

    def last(arn) = arn.split(%r{[:/]}).last
    def joined(*parts) = parts.flatten.compact.map(&:to_s).reject(&:empty?).join(" · ")

    # The title, summary and related resources a type's describer gives.
    def describe_type(resource_type, name, arn, details)
      method = "describe_#{resource_type.tr(':/-', '___')}"
      respond_to?(method, true) ? send(method, name, arn, details) : [name, nil]
    end

    def describe_servicediscovery_service(name, _arn, info)
      type = info["namespace_type"]
      namespace = type == "DNS_PRIVATE" ? "private DNS" : type&.downcase&.tr("_", " ")
      [info["dns_name"] || name, joined(namespace, info["service"] && "→ #{info['service']}")]
    end

    def describe_route53_hostedzone(name, _arn, info)
      [info["domain"] || name, joined(if info["private"]
                                        "private"
                                      else
                                        (info["private"] == false ? "public" : nil)
                                      end,
                                      info["records"] && "#{info['records']} records", info["comment"])]
    end

    def describe_route53_healthcheck(name, _arn, info)
      target = info["domain"] && [info["domain"], info["port"] && ":#{info['port']}", info["path"]].compact.join
      [target || name, info["check_type"]]
    end

    def describe_ecs_service(name, _arn, info)
      running = info["desired"] && "#{info['running']} of #{info['desired']} running"
      [name, joined(running, info["cluster"] && "in #{info['cluster']}", info["launch_type"]&.capitalize),
       ecs_service_related(info)]
    end

    def ecs_service_related(info)
      related = {}
      related["Task definition"] = [[info["task_definition"], info["task_definition_arn"]]] if info["task_definition"]
      groups = Array(info["security_group_refs"]).map { |g| [g["name"], g["arn"]] }
      related[groups.one? ? "Security group" : "Security groups"] = groups if groups.any?
      related
    end

    def describe_ecs_task_definition(_name, arn, _info)
      family, revision = last_two(arn)
      [family, "revision #{revision}"]
    end

    def describe_elasticloadbalancing_targetgroup(_name, arn, info)
      [arn.split("/")[-2], joined(info["protocol"] && "#{info['protocol']} :#{info['port']}", info["target_type"],
                                  info["service"] && "→ #{info['service']}",
                                  info["health_path"] && "health #{info['health_path']}")]
    end

    def describe_elasticloadbalancing_listener_rule_app(name, arn, info)
      match = joined(Array(info["hosts"]), Array(info["paths"]))
      to = if info["forward_to"] then "→ #{info['forward_to'].split('/')[-2]}"
           elsif info["redirect_to"] then "redirect to #{info['redirect_to']}"
           end
      return [name, nil] if match.empty? && to.nil?

      [match.empty? ? "Default rule" : match,
       joined(to, "on #{arn.split('/')[2]}", info["priority"] && "priority #{info['priority']}")]
    end

    def describe_elasticloadbalancing_loadbalancer_app(_name, arn, info)
      [arn.split("/")[-2],
       joined(Array(info["services"]).size.positive? ? "#{Array(info['services']).size} ECS services behind it" : nil)]
    end

    def describe_cloudfront_distribution(name, _arn, info)
      aliases = Array(info["aliases"])
      [aliases.first || info["domain"] || name,
       joined(aliases.size > 1 ? "+#{aliases.size - 1} more domains" : nil,
              Array(info["origins"]).first && "from #{Array(info['origins']).first}", info["comment"])]
    end

    def describe_lambda_function(name, _arn, info)
      [name, joined(info["description"], info["runtime"], info["memory"] && "#{info['memory']} MB")]
    end

    def describe_lambda_function_version(_name, arn, _info)
      function, version = arn.split(":").last(2)
      [function, "version #{version}"]
    end

    def describe_sqs_queue(name, _arn, info)
      dlq = info["dead_letter_queue"] ? "dead letters go to #{last(info['dead_letter_queue'])}" : nil
      dlq ||= "no dead-letter queue" if info.key?("retention_days")
      retention = info["retention_days"] && "keeps messages #{info['retention_days']} days"
      [name, joined(info["fifo"] ? "FIFO" : nil, dlq, retention)]
    end

    def describe_ec2_security_group(name, _arn, info)
      ingress = Array(info["ingress"]).map { |p| port_range(p) }.uniq
      [info["name"] || name, joined(info["description"], ingress.any? ? "allows #{ingress.first(3).join(', ')}" : nil)]
    end

    def describe_ec2_security_group_rule(name, _arn, info)
      return [name, nil] unless info["group"]

      direction = info["egress"] ? "out to" : "in from"
      [joined(port_range(info), "#{direction} #{info['source']}"), joined(info["description"], "on #{info['group']}")]
    end

    def describe_ec2_network_interface(name, _arn, info)
      type = info["interface_type"] == "interface" ? nil : info["interface_type"]
      [info["description"] || name, joined(type, info["private_ip"], info["status"])]
    end

    def describe_iam_role(name, _arn, info)
      who = Array(info["assumed_by"]).map { |p| p.sub(".amazonaws.com", "").sub(/\Aarn:aws:iam::(\d+):/, '\1 ') }
      [name, joined(info["description"], who.any? ? "used by #{who.first(2).join(', ')}" : nil)]
    end

    def describe_ssm_parameter(_name, arn, _info)
      path = "/#{arn.split(':parameter/', 2).last}"
      [path.split("/").last, path]
    end

    def describe_logs_log_group(_name, arn, _info)
      [arn.split(":log-group:", 2).last.delete_suffix(":*"), nil]
    end

    def describe_config_config_rule(name, arn, _info)
      owner = arn[%r{config-rule/aws-service-rule/([^/]+)}, 1]
      [name.split("/").last, owner && "managed by #{owner.sub('.amazonaws.com', '')}"]
    end

    def last_two(arn)
      arn.split("/").last.split(":")
    end

    def port_range(perm)
      protocol = perm["protocol"].to_s == "-1" ? "all traffic" : perm["protocol"].to_s.upcase
      return protocol if perm["from_port"].nil? || perm["protocol"].to_s == "-1"

      port = perm["from_port"] == perm["to_port"] ? perm["from_port"].to_s : "#{perm['from_port']}–#{perm['to_port']}"
      "#{protocol} #{port}"
    end
  end
end
