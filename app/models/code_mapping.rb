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

  # The person picked the resource among the candidates.
  def confirm!(arn)
    update!(level: "confirmed", arns: [arn], confirmed_by: "person")
  end

  def confirmed_by_state?
    confirmed_by == "state"
  end
end
