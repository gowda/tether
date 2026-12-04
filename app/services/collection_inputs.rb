# frozen_string_literal: true

class CollectionInputs
  ACCOUNT_FIELDS = %i[account_id role_arn external_id region resource_explorer_view_arn].freeze
  REPOSITORY_FIELDS = %i[name github_id default_branch branches terraform_dir local_path].freeze

  def initialize(source)
    @source_values = values(source)
    @accounts = account_rows(source).index_by(&:first) if source.is_a?(Repository)
  end

  def unchanged?(source)
    return false unless values(source) == @source_values

    !@accounts || account_rows(source).index_by(&:first) == @accounts
  end

  private

  def values(source)
    fields = source.is_a?(AwsAccount) ? ACCOUNT_FIELDS : REPOSITORY_FIELDS
    source.attributes.values_at(*fields.map(&:to_s))
  end

  def account_rows(source)
    scope = AwsAccount.where(project_id: source.project_id)
    scope = scope.where(id: @accounts.keys) if @accounts
    scope.pluck(:id, *ACCOUNT_FIELDS)
  end
end
