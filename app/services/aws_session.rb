# frozen_string_literal: true

# AWS clients for one account, through its read-only role. The base
# credentials come from the default chain: the ECS task role when hosted,
# the developer's SSO session locally. Nothing is stored.
class AwsSession
  SESSION_NAME = "tether"

  def initialize(account)
    @account = account
    @clients = {}
  end

  class UnverifiedAccount < Tether::Error; end

  def credentials
    return @credentials if @credentials
    raise UnverifiedAccount, "Configure a read-only role first" if @account.role_arn.blank?

    assumed = Aws::AssumeRoleCredentials.new(
      role_arn: @account.role_arn, external_id: @account.external_id,
      role_session_name: SESSION_NAME, duration_seconds: 3600,
      client: Aws::STS::Client.new(region: @account.region)
    )
    identity = Aws::STS::Client.new(region: @account.region, credentials: assumed).get_caller_identity
    unless identity.account == @account.account_id
      raise UnverifiedAccount, "credentials are for account #{identity.account}, expected #{@account.account_id}"
    end

    @credentials = assumed
  end

  def client(klass, region: @account.region)
    @clients[[klass, region]] ||= klass.new(region: region, credentials: credentials)
  end

  def sts = client(Aws::STS::Client)
  def s3 = client(Aws::S3::Client)
  def resource_explorer = client(Aws::ResourceExplorer2::Client)
  def ecs(region = @account.region) = client(Aws::ECS::Client, region: region)
  def elb(region = @account.region) = client(Aws::ElasticLoadBalancingV2::Client, region: region)
  def cloudwatch(region = @account.region) = client(Aws::CloudWatch::Client, region: region)
  def sqs(region = @account.region) = client(Aws::SQS::Client, region: region)
  def cost_explorer = client(Aws::CostExplorer::Client, region: "us-east-1")

  SERVICES = {
    ecs: "ECS", elb: "ElasticLoadBalancingV2", sqs: "SQS", ec2: "EC2", iam: "IAM", lambda: "Lambda",
    route53: "Route53", cloudfront: "CloudFront", servicediscovery: "ServiceDiscovery", cloudwatch: "CloudWatch",
    rds: "RDS"
  }.freeze

  def for_service(service, region)
    client(Aws.const_get(SERVICES.fetch(service))::Client, region: region)
  end

  # Environment variables for a child process, such as terraform, that
  # should act through the same role.
  def env
    creds = credentials.credentials
    { "AWS_ACCESS_KEY_ID" => creds.access_key_id, "AWS_SECRET_ACCESS_KEY" => creds.secret_access_key,
      "AWS_SESSION_TOKEN" => creds.session_token, "AWS_REGION" => @account.region }
  end
end
