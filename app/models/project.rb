# frozen_string_literal: true

# A workspace's project: one or more AWS accounts and the Terraform
# repositories that manage them. Everything Tether indexes belongs to one.
class Project < ApplicationRecord
  belongs_to :workspace
  has_many :aws_accounts, dependent: :destroy
  has_many :repositories, dependent: :destroy
  has_many :application_repositories, dependent: :delete_all
  has_many :sync_runs, dependent: :destroy
  has_many :capabilities, dependent: :destroy
  has_one :github_installation, dependent: :destroy

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: { scope: :workspace_id }, format: { with: /\A[a-z0-9-]+\z/ }

  before_validation { self.slug ||= name.to_s.parameterize }

  def scanning?
    sync_runs.exists?(kind: SyncRun::SCAN_KINDS, status: %w[queued running])
  end

  def setting(key)
    Setting.find_by(project: self, key: key)&.value
  end

  def set_setting(key, value)
    Setting.find_or_initialize_by(project: self, key: key).update!(value: value.to_s)
  end
end
