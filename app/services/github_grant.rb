# frozen_string_literal: true

class GithubGrant
  class StaleAuthorization < StandardError; end

  def self.revoke(installation_id, repository_ids: nil)
    project = GithubInstallation.find_by(installation_id: installation_id)&.project
    new(project).revoke(installation_id, repository_ids: repository_ids) if project
  end

  def initialize(project)
    @project = project
  end

  def replace!(expected_grant_id: nil, **attributes)
    SourceLock.synchronize(@project.id) do
      @project.with_lock do
        current = @project.github_installation
        if expected_grant_id && current&.id != expected_grant_id
          raise StaleAuthorization, "The GitHub grant changed. Start again from Repositories in Tether."
        end

        current&.destroy!
        grant = @project.create_github_installation!(**attributes)
        reconcile(grant)
      end
    end
  end

  def revoke(installation_id, repository_ids:)
    SourceLock.synchronize(@project.id) do
      @project.with_lock do
        grant = GithubInstallation.find_by(project: @project, installation_id: installation_id)
        revoke_grant(grant, repository_ids) if grant
      end
    end
  end

  private

  def revoke_grant(grant, ids)
    repositories = @project.repositories.where(github_grant_id: grant.id)
    if ids
      remaining = grant.repository_ids - ids
      return if remaining == grant.repository_ids

      repositories = repositories.where(github_id: ids)
      grant.update!(repository_ids: remaining)
    end
    repositories.find_each { |repo| SourceDisconnect.new(repo).call }
    grant.destroy! unless ids
  end

  def reconcile(grant)
    connected = @project.repositories.where.not(github: nil)
    connected.where(github_id: grant.repository_ids).update_all(github_grant_id: grant.id)
    connected.where.not(github_grant_id: grant.id).or(connected.where(github_grant_id: nil)).find_each do |repository|
      SourceDisconnect.new(repository).call
    end
  end
end
