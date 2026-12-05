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
    remove_account_mappings(state, inventory)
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

  def remove_account_mappings(state, inventory)
    indexed = (state.pluck(:arn) + inventory.pluck(:arn)).compact.to_set
    retained = InventoryItem.where(project_id: @project_id, arn: indexed.to_a)
                            .where.not(account: @source.slug).distinct.pluck(:arn).to_set
    prune_account_mappings(indexed, retained)
  end

  def prune_account_mappings(indexed, retained)
    CodeMapping.where(project_id: @project_id).find_each do |mapping|
      arns = mapping.arns.reject { |arn| removed_arn?(arn, indexed, retained) }
      candidates = mapping.candidates.reject { |arn| removed_arn?(arn, indexed, retained) }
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

  def removed_arn?(arn, indexed, retained)
    retained.exclude?(arn) && (indexed.include?(arn) || arn.split(":", 6)[4] == @source.account_id)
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
  end
end
