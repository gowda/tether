# frozen_string_literal: true

class StateUpload
  def initialize(source)
    @source = source
  end

  def read!
    context = ProjectContext.new(@source.repository.project)
    collector = Tether::Collectors::State.new(config: context.config, store: context.store, s3_client: nil)
    account = context.config.account(@source.aws_account.slug)
    count = collector.load(account, @source.key, @source.content)
    @source.update!(resources_count: count, read_at: Time.current, error: nil)
  rescue JSON::ParserError, Tether::Error
    @source.errors.add(:file, "must be a valid Terraform state file")
    raise ActiveRecord::RecordInvalid, @source
  end
end
