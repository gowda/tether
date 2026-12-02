# frozen_string_literal: true

# Creates a workspace and its owner from the apex host. The owner's email
# comes from Google sign-in, with its Workspace domain as the sign-in domain.
# In development the email is typed, and its domain is used instead.
class WorkspaceSignup
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :name, :string
  attribute :slug, :string
  attribute :email, :string
  attribute :domain, :string

  validates :name, presence: true
  validates :email, presence: true
  validate do
    errors.add(:email, "is not an email address") if email.present? && !owner_email.match?(URI::MailTo::EMAIL_REGEXP)
  end

  attr_reader :workspace, :owner

  # The slug is what people see as the workspace's address.
  def self.human_attribute_name(attribute, options = {})
    attribute.to_s == "slug" ? "Address" : super
  end

  def save
    return false unless valid?

    ActiveRecord::Base.transaction do
      @workspace = Workspace.create!(name: name.strip, slug: chosen_slug, sso_domains: [sign_in_domain])
      @owner = User.find_or_create_by!(email: owner_email)
      @workspace.memberships.create!(user: @owner, role: "owner")
    end
    true
  rescue ActiveRecord::RecordInvalid => e
    e.record.errors.each do |error|
      attribute = e.record.is_a?(Workspace) && error.attribute == :slug ? :slug : :base
      errors.add(attribute, attribute == :slug ? error.message : error.full_message)
    end
    false
  end

  # The company part of the sign-in domain: acme for acme.example.
  def suggested_slug
    sign_in_domain.split(".").first.to_s.parameterize
  end

  private

  def chosen_slug
    slug.to_s.strip.downcase.presence || suggested_slug
  end

  def owner_email
    email.to_s.strip.downcase
  end

  # The Workspace domain from Google, or the domain of the typed email.
  def sign_in_domain
    domain.presence || owner_email.split("@").last.to_s
  end
end
