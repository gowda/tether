# frozen_string_literal: true

require "securerandom"

# Where the Terraform state of a repository in one environment comes from:
# a file uploaded by hand, or an object in S3 read through the role of an
# AWS account. Tether only uses it to confirm what the code already maps.
class StateSource < ApplicationRecord
  belongs_to :repository
  belongs_to :aws_account

  attr_accessor :file, :content

  validates :environment, presence: true, uniqueness: { scope: :repository_id }
  validate :one_place

  before_validation :read_file
  before_validation :set_key

  def upload?
    bucket.blank?
  end

  def place
    upload? ? "Uploaded file" : "s3://#{bucket}/#{object_key}"
  end

  private

  def read_file
    self.content = file.read if file.respond_to?(:read)
  end

  # The key that names this state in the index: the S3 location, or a
  # random name for an upload.
  def set_key
    self.bucket = bucket.to_s.strip.presence
    self.object_key = object_key.to_s.strip.delete_prefix("/").presence
    if bucket
      self.content = nil
      self.key = "s3://#{bucket}/#{object_key}"
    elsif key.blank? || key.start_with?("s3://")
      self.key = "uploads/#{SecureRandom.uuid}.tfstate"
    end
  end

  def one_place
    if bucket
      if object_key.blank?
        errors.add(:object_key,
                   "is missing. Give the state file's path, such as env/uat/terraform.tfstate")
      end
    elsif object_key
      errors.add(:bucket, "is missing. Give the S3 bucket that holds the state file")
    elsif content.blank?
      errors.add(:file, "is missing. Choose a .tfstate file, or give the S3 bucket and path below")
    end
  end
end
