# frozen_string_literal: true

# One run of a background job: what it read, what it wrote, how it ended.
class SyncRun < ApplicationRecord
  belongs_to :project
  STATUSES = %w[queued running succeeded failed].freeze
  ACCOUNT_JOBS = %w[access state discovery].freeze
  ACCOUNT_BUTTONS = %w[access discovery].freeze
  SCAN_KINDS = %w[discovery state history].freeze
  SCAN_BUTTONS = %w[scan_all scan_now].freeze
  validates :status, inclusion: { in: STATUSES }

  scope :latest_first, -> { order(created_at: :desc) }

  scope :active_collection, -> { where(status: %w[queued running], updated_at: TrackedJob::COLLECTION_LIMIT.ago..) }

  after_commit :broadcast, on: %i[create update]
  after_commit :broadcast_scan_buttons, on: %i[create update]

  def self.latest(project, kind, subject)
    where(project: project, kind: kind, subject: subject).latest_first.first
  end

  def self.latest_finished(project, kind, subject)
    where(project: project, kind: kind, subject: subject, status: %w[succeeded failed]).latest_first.first
  end

  def dom_id
    "sync_run_#{kind}_#{subject.parameterize}"
  end

  def log_dom_id
    "sync_run_#{id}_log"
  end

  def running?
    %w[queued running].include?(status)
  end

  def say(line)
    update_columns(log: "#{log}#{line}\n", updated_at: Time.current)
    broadcast
  end

  def run
    yield self
    update!(status: "succeeded", finished_at: Time.current)
  rescue StandardError => e
    update!(status: "failed", error: "#{e.class}: #{e.message}"[0, 500], finished_at: Time.current)
    raise
  end

  private

  def broadcast
    broadcast_replace_later_to([project, "sync_runs"], target: dom_id,
                                                       partial: "sync_runs/sync_run", locals: { sync_run: self })
    broadcast_replace_later_to([project, "sync_runs"], target: log_dom_id,
                                                       partial: "sync_runs/log", locals: { sync_run: self })
    broadcast_account_job
  end

  # A scan is going while any of its runs is; only a change of status can
  # change that, and log lines do not commit.
  def broadcast_scan_buttons
    return unless SCAN_KINDS.include?(kind)

    SCAN_BUTTONS.each do |name|
      broadcast_replace_later_to([project, "sync_runs"], target: name, partial: "scans/button",
                                                         locals: { name: name, project: project },
                                                         attributes: { method: :morph })
    end
  end

  def broadcast_account_job
    return unless ACCOUNT_BUTTONS.include?(kind)

    account = project.aws_accounts.find_by(slug: subject)
    return unless account

    { kind => "accounts/job", "#{kind}_row" => "accounts/row_job" }.each do |target, partial|
      broadcast_replace_later_to([project, "sync_runs"], target: ActionView::RecordIdentifier.dom_id(account, target),
                                                         partial: partial, locals: { account: account, kind: kind },
                                                         attributes: { method: :morph })
    end
  end
end
