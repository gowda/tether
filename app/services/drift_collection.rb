# frozen_string_literal: true

# Collects drift findings for one repository environment.
class DriftCollection
  def run(repository, environment, run, commit:)
    account = account_for(repository, environment)
    branch = repository.branch_for(environment) or raise "no branch for #{environment} in #{repository.name}"
    findings = RepositoryCheckout.new(repository).open do |path|
      log = ->(line) { run.say(line) }
      TerraformPlan.new(repository, branch, AwsSession.new(account).env, log: log, checkout_path: path).drift
    end
    commit.call { record(repository, environment, findings) }
    run.say("#{findings.size} resources drifted")
  end

  private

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
