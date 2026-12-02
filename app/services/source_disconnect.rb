# frozen_string_literal: true

class SourceDisconnect
  def initialize(source)
    @source = source
    @project_id = source.project_id
  end

  def call
    SourceLock.synchronize(@project_id) do
      @source.reload
      ApplicationRecord.transaction do
        @source.is_a?(AwsAccount) ? remove_account_data : remove_repository_data
        @source.destroy!
      end
    end
  end

  private

  def remove_account_data
    state = StateResource.where(project_id: @project_id, account: @source.slug)
    inventory = InventoryItem.where(project_id: @project_id, account: @source.slug)
    remove_account_mappings((state.pluck(:arn) + inventory.pluck(:arn)).compact.to_set)
    remove_account_drift(state)
    state.delete_all
    inventory.delete_all
    [CostLine, HealthSignal].each { |model| model.where(project_id: @project_id, account: @source.slug).delete_all }
    Setting.where(project_id: @project_id, key: "discovery:#{@source.account_id}").delete_all
    SyncRun.where(project_id: @project_id, kind: %w[access discovery cost health], subject: @source.slug).delete_all
  end

  def remove_account_drift(state)
    state.distinct.pluck(:repository, :environment).each do |repository, environment|
      DriftFinding.where(project_id: @project_id, repository: repository, environment: environment).delete_all
    end
  end

  def remove_account_mappings(indexed)
    CodeMapping.where(project_id: @project_id).find_each do |mapping|
      arns = mapping.arns.reject { |arn| account_arn?(arn, indexed) }
      candidates = mapping.candidates.reject { |arn| account_arn?(arn, indexed) }
      next if [arns, candidates] == [mapping.arns, mapping.candidates]

      if arns.empty? && candidates.empty?
        mapping.destroy!
      elsif arns.empty?
        mapping.update!(arns: arns, candidates: candidates, level: "ambiguous", confirmed_by: nil)
      else
        mapping.update!(arns: arns, candidates: candidates)
      end
    end
  end

  def account_arn?(arn, indexed)
    indexed.include?(arn) || arn.split(":", 6)[4] == @source.account_id
  end

  def remove_repository_data
    drift = DriftFinding.where(project_id: @project_id, repository: @source.name)
    environments = @source.branches.keys | @source.state_sources.pluck(:environment)
    environments |= drift.distinct.pluck(:environment)
    [StateResource, ResourceCommit, ResourceBlock].each do |model|
      model.where(project_id: @project_id, repository: @source.name).delete_all
    end
    drift.delete_all
    runs = SyncRun.where(project_id: @project_id)
    runs.where(kind: %w[state history], subject: @source.name).delete_all
    runs.where(kind: "drift", subject: environments.map { |environment| "#{@source.name}-#{environment}" }).delete_all
    remove_checkout
  end

  def remove_checkout
    return if @source.local_path.present?

    root = Rails.root.join("storage", "repos", @project_id.to_s)
    path = Pathname.new(@source.checkout_path).expand_path
    return unless path.to_s.start_with?("#{root}/") && path.exist?

    FileUtils.remove_entry_secure(path)
  end
end
