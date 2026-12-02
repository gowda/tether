# frozen_string_literal: true

class GithubGrant
  def initialize(project)
    @project = project
  end

  def replace!(**attributes)
    SourceLock.synchronize(@project.id) do
      @project.with_lock do
        @project.github_installation&.destroy!
        grant = @project.create_github_installation!(**attributes)
        reconcile(grant)
      end
    end
  end

  private

  def reconcile(grant)
    connected = @project.repositories.where.not(github: nil)
    connected.where(github_id: grant.repository_ids).update_all(github_grant_id: grant.id)
    connected.where.not(github_grant_id: grant.id).or(connected.where(github_grant_id: nil)).find_each do |repository|
      SourceDisconnect.new(repository).call
    end
  end
end
