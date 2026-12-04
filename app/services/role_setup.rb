# frozen_string_literal: true

# The read-only role an account needs, written three ways: console steps,
# Terraform and CloudFormation. The role trusts Tether's own role and
# requires the account's external ID.
class RoleSetup
  MISSING_PRINCIPAL = "Set TETHER_TRUSTED_PRINCIPAL to make role setup available."
  MANAGED_POLICY = "arn:aws:iam::aws:policy/ReadOnlyAccess"

  def initialize(account)
    @account = account
  end

  def self.trusted_principal
    ENV["TETHER_TRUSTED_PRINCIPAL"].presence
  end

  delegate :trusted_principal, to: :class

  def trust_policy
    principal = trusted_principal
    return unless principal

    JSON.pretty_generate(
      "Version" => "2012-10-17",
      "Statement" => [{
        "Effect" => "Allow",
        "Principal" => { "AWS" => principal },
        "Action" => "sts:AssumeRole",
        "Condition" => { "StringEquals" => { "sts:ExternalId" => @account.external_id } }
      }]
    )
  end

  def terraform
    principal = trusted_principal
    return unless principal

    terraform_template(principal)
  end

  # The same file the deployment publishes to S3 for quick-create links.
  TEMPLATE = Rails.root.join("config/cloudformation/tether-read-only.yml")

  def self.cloudformation_template
    TEMPLATE.read
  end

  # The template for this account alone: both values written in and no
  # parameters, so the stack needs no input. Quick create keeps the
  # published template, whose parameters the link fills in.
  def cloudformation
    principal = trusted_principal
    return unless principal

    self.class.cloudformation_template
        .sub(/^Parameters:\n(?:[ \t]+.*\n)+/, "")
        .gsub("!Ref TrustedPrincipal", JSON.generate(principal))
        .gsub("!Ref ExternalId", JSON.generate(@account.external_id))
  end

  # A link that opens the stack in the AWS console with both parameters
  # filled in. It needs the template at a public S3 URL.
  def quick_create_url
    template = ENV["TETHER_CFN_TEMPLATE_URL"].presence
    principal = trusted_principal
    return unless template && principal

    query = { templateURL: template, stackName: "tether-read-only",
              param_TrustedPrincipal: principal, param_ExternalId: @account.external_id }.to_query
    "https://#{@account.region}.console.aws.amazon.com/cloudformation/home?region=#{@account.region}" \
      "#/stacks/quickcreate?#{query}"
  end

  def manual_steps
    [
      "Open IAM in account #{@account.account_id} and choose Roles, then Create role.",
      "Choose Custom trust policy and paste the trust policy below.",
      "Attach the AWS managed policy ReadOnlyAccess.",
      "Name the role #{AwsAccount::ROLE_NAME} and create it.",
      "Copy the role ARN and paste it into Tether, then run the access check."
    ]
  end

  private

  def terraform_template(principal)
    <<~HCL
      resource "aws_iam_role" "tether_read_only" {
        name                 = "#{AwsAccount::ROLE_NAME}"
        description          = "Read-only access for Tether"
        max_session_duration = 3600
        assume_role_policy = jsonencode({
          Version = "2012-10-17"
          Statement = [{
            Effect    = "Allow"
            Principal = { AWS = "#{principal}" }
            Action    = "sts:AssumeRole"
            Condition = { StringEquals = { "sts:ExternalId" = "#{@account.external_id}" } }
          }]
        })
      }

      resource "aws_iam_role_policy_attachment" "tether_read_only" {
        role       = aws_iam_role.tether_read_only.name
        policy_arn = "#{MANAGED_POLICY}"
      }

      output "tether_role_arn" {
        value = aws_iam_role.tether_read_only.arn
      }
    HCL
  end
end
