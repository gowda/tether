# frozen_string_literal: true

require "securerandom"

# An AWS account that Tether reads through a read-only role. The role trusts
# Tether's own role and requires the external ID.
class AwsAccount < ApplicationRecord
  ROLE_NAME = "TetherReadOnly"

  belongs_to :project
  has_many :state_sources, dependent: :destroy

  normalizes :account_id, with: ->(id) { id.to_s.strip }
  validates :name, presence: true, uniqueness: { scope: :project_id }
  validates :slug, presence: true, uniqueness: { scope: :project_id }
  validates :account_id, presence: true, uniqueness: { scope: :project_id },
                         format: { with: /\A\d{12}\z/, message: "must be the 12 digits of the AWS account ID" }
  validates :region, presence: true
  validates :role_arn, format: { with: %r{\Aarn:aws:iam::\d{12}:role/.+\z},
                                 message: "must be a role ARN, such as arn:aws:iam::111111111111:role/TetherReadOnly" },
                       allow_blank: true

  before_validation(on: :create) { self.external_id ||= "tether-#{SecureRandom.hex(12)}" }
  before_validation(on: :create) { self.slug ||= free_slug }

  before_update :clear_verification, if: :identity_changed?

  def suggested_role_arn
    "arn:aws:iam::#{account_id}:role/#{ROLE_NAME}"
  end

  def verified?
    verified_at.present? && verification["ok"] == true
  end

  def label
    "#{name} · #{account_id}"
  end

  private

  def identity_changed?
    will_save_change_to_role_arn? || will_save_change_to_external_id? || will_save_change_to_account_id?
  end

  def clear_verification
    self.verification = {}
    self.verified_at = nil
  end

  # The stable key of the account, made once from its name: develop for
  # "Develop", develop-2 when develop is taken. Renaming keeps it.
  def free_slug
    base = name.to_s.parameterize.presence || "account"
    taken = project ? project.aws_accounts.pluck(:slug) : []
    candidate = base
    number = 1
    candidate = "#{base}-#{number += 1}" while taken.include?(candidate)
    candidate
  end
end
