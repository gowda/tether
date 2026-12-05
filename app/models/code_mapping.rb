# frozen_string_literal: true

# A resource block in a repository and the AWS resources it describes in one
# environment. An empty environment means the repository has no branch per
# environment, so the block may describe resources in any of them.
class CodeMapping < ApplicationRecord
  LEVELS = %w[confirmed matched ambiguous].freeze

  belongs_to :project
  belongs_to :repository

  validates :level, inclusion: { in: LEVELS }
  validates :block_address, presence: true, uniqueness: { scope: %i[repository_id environment path] }

  scope :mapped, -> { where(level: %w[confirmed matched]) }
  scope :ambiguous, -> { where(level: "ambiguous") }

  # The blocks of a repository in the environment on screen, the ones that
  # need a choice first.
  scope :in_environment, lambda { |environment|
    where(environment: [environment.to_s, ""])
      .in_order_of(:level, %w[ambiguous matched confirmed])
      .order(:path, :first_line)
  }

  def mapping_level_label
    case level
    when "confirmed" then confirmed_by_state? ? "Confirmed by state" : "Confirmed by you"
    when "matched" then "Matched by name"
    else "More than one fits"
    end
  end

  def mapping_block
    attributes.slice("branch", "path", "first_line", "last_line").merge("sha" => commit["sha"])
  end

  # The person picked the resource among the candidates.
  def confirm!(arn)
    update!(level: "confirmed", arns: [arn], confirmed_by: "person")
  end

  def confirmed_by_state?
    confirmed_by == "state"
  end
end
