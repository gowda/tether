# frozen_string_literal: true

# A Terraform repository: where its code lives and which branch each
# environment deploys from.
class Repository < ApplicationRecord
  class GrantChanged < Tether::Error; end

  belongs_to :project
  has_many :code_mappings, dependent: :delete_all
  has_many :state_sources, dependent: :destroy
  has_many :application_repositories, dependent: :delete_all
  validates :name, presence: true, uniqueness: { scope: :project_id }
  validates :github, format: { with: %r{\A[\w.-]+/[\w.-]+\z}, message: "must be owner/name, such as acme/shop" },
                     allow_blank: true
  validate :valid_application_name, if: :will_save_change_to_name?
  validates :github_id, uniqueness: { scope: :project_id }, allow_nil: true
  validates :local_path, presence: { message: "is needed for a repository that is not on GitHub" },
                         unless: -> { github.present? }

  # The project's repository for a repository of the GitHub App installation,
  # connected now if it was not, with its code history read in the background.
  def self.connect(project, repo, grant)
    SourceLock.synchronize(project.id) do
      project.with_lock do
        current = project.github_installation
        unless current&.id == grant.id && current.repository_ids.include?(repo.id)
          raise GrantChanged, "The GitHub repository grant changed. Connect the repository again."
        end

        repository = project.repositories.find_or_initialize_by(github_id: repo.id)
        changed = repository.github_grant_id != grant.id
        repository.assign_attributes(name: repository.name || repo.full_name, github: repo.full_name,
                                     github_grant_id: grant.id, default_branch: repo.default_branch)
        repository.save!
        CodeHistoryJob.perform_later(repository) if changed
        repository
      end
    end
  end

  def github_url
    "https://github.com/#{github}" if github.present?
  end

  # The block's lines on GitHub, at the commit that was read when known, so
  # the link keeps pointing at the same lines after the branch moves on.
  def github_blob_url(block)
    return unless github && block

    ref = block["sha"].presence || block["branch"]
    "https://github.com/#{github}/blob/#{ref}/#{block['path']}#L#{block['first_line']}-L#{block['last_line']}"
  end

  def github_commit_url(sha)
    "https://github.com/#{github}/commit/#{sha}" if github && sha
  end

  # The configured local path or legacy path used in project configuration.
  # RepositoryCheckout opens a temporary clone for each remote collection.
  def checkout_path
    local_path.presence || Rails.root.join("storage", "repos", project_id.to_s, name).to_s
  end

  def branch_for(environment)
    branches[environment]
  end

  private

  def valid_application_name
    return unless project && name

    existing = ApplicationNames.registered(project, except_repository: id) + ProjectContext.new(project).category_names
    message = ApplicationNames.error(name, existing)
    errors.add(:name, message) if message
  end
end
