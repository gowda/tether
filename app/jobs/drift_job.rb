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
      DriftCollection.new.run(repository, environment, run, commit: method(:commit_source))
    end
  end

  private

  def run_target(repository, environment)
    [repository.project, "drift", "#{repository.name}-#{environment}"]
  end
end
