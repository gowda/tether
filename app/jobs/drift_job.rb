# frozen_string_literal: true

# Runs a refresh-only plan of one repository and environment through the
# account's read-only role, and records what changed outside Terraform.
# The plan takes no lock and changes nothing.
class DriftJob < TrackedJob
  limits_concurrency key: ->(repository, environment) { "drift-#{repository.id}-#{environment}" },
                     duration: COLLECTION_LIMIT

  def perform(repository, environment)
    return unless Rails.configuration.x.drift_detection

    track do |run|
      account = account_for(repository, environment)
      branch = repository.branch_for(environment) or raise "no branch for #{environment} in #{repository.name}"
      findings = RepositoryCheckout.new(repository).open do |path|
        log = ->(line) { run.say(line) }
        TerraformPlan.new(repository, branch, AwsSession.new(account).env, log: log, checkout_path: path).drift
      end
      commit_source { record(repository, environment, findings) }
      run.say("#{findings.size} resources drifted")
    end
  end

  private

  def run_target(repository, environment)
    [repository.project, "drift", "#{repository.name}-#{environment}"]
  end

  # The account that holds the state of this repository and environment.
  def account_for(repository, environment)
    slug = StateResource.where(project: repository.project, repository: repository.name, environment: environment)
                        .pick(:account)
    raise "no state for #{repository.name} in #{environment}" unless slug

    repository.project.aws_accounts.find_by!(slug: slug)
  end

  def record(repository, environment, findings)
    scope = DriftFinding.where(project: repository.project, repository: repository.name, environment: environment)
    scope.where.not(address: findings.pluck(:address)).delete_all
    findings.each do |finding|
      record = scope.find_or_initialize_by(address: finding[:address])
      record.first_seen_at ||= Time.current
      record.update!(tf_type: finding[:type], drift: finding[:drift])
    end
  end
end
