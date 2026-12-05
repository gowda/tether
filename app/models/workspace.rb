# frozen_string_literal: true

# A workspace of Tether, reached at its own subdomain: <slug>.<Tether host>.
# It owns projects; people join it through memberships, and sign in with a
# Google Workspace account from one of its SSO domains.
class Workspace < ApplicationRecord
  RESERVED_SLUGS = %w[www app auth api admin login static assets status mail].freeze

  has_many :projects, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships

  normalizes :sso_domains, with: ->(domains) { Array(domains).map { |d| d.to_s.strip.downcase }.reject(&:empty?).uniq }

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true,
                   format: { with: /\A[a-z0-9]([a-z0-9-]{0,38}[a-z0-9])?\z/,
                             message: "must be 1 to 40 lowercase letters, digits or -, and not start or end with -" },
                   exclusion: { in: RESERVED_SLUGS,
                                message: ->(_workspace, data) { "must not be #{data[:value]}, which Tether reserves" } }

  before_validation { self.slug ||= name.to_s.parameterize }

  # Whether a Google account may try to sign in here. A membership still
  # decides whether it gets in.
  def sso_domain?(domain)
    sso_domains.include?(domain.to_s.downcase)
  end

  def active_member(email)
    memberships.joins(:user).where(status: "active", users: { email: email.to_s.downcase }).first
  end

  def url(path = "/")
    TenantHost.url(slug, path)
  end
end
