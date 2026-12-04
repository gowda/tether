# frozen_string_literal: true

# The resource index in PostgreSQL. It answers the same calls as the
# command-line tool's SQLite store (lib/tether/store.rb), so the collectors,
# the catalog and the topology work unchanged.
require_relative "../../lib/tether/hosted_state_attributes"

class IndexStore
  def initialize(project, commit: ->(&write) { write.call })
    @project = project
    @commit = commit
  end

  def replace_state(account, state_key, rows)
    StateResource.transaction do
      state_scope.where(account: account, state_key: state_key).delete_all
      records = rows.map { |row| state_record(account, state_key, row) }
      StateResource.insert_all!(records.map { |r| r.merge(project_id: @project.id) }) if records.any?
    end
  end

  def prune_state(account, keep_keys)
    state_scope.where(account: account).where.not(state_key: keep_keys).delete_all
  end

  def replace_inventory(account, rows)
    InventoryItem.transaction do
      inventory_scope.where(account: account).delete_all
      records = rows.uniq { |row| row[:arn] }.map do |row|
        { account: account, arn: row[:arn], service: row[:service], resource_type: row[:resource_type],
          region: row[:region], tags: row[:tags] || {}, details: row[:details] || {} }
      end
      InventoryItem.insert_all!(records.map { |r| r.merge(project_id: @project.id) }) if records.any?
    end
  end

  def replace_history(repository, environment, rows)
    @commit.call do
      ResourceCommit.transaction do
        commit_scope.where(repository: repository, environment: environment).delete_all
        records = rows.map do |row|
          row.slice(:branch, :block_address, :sha, :authored_at, :author, :subject)
             .merge(repository: repository, environment: environment)
        end
        ResourceCommit.insert_all!(records.map { |r| r.merge(project_id: @project.id) }) if records.any?
      end
    end
  end

  def replace_blocks(repository, environment, rows)
    @commit.call do
      ResourceBlock.transaction do
        block_scope.where(repository: repository, environment: environment).delete_all
        records = rows.map { |row| row.merge(repository: repository, environment: environment) }
        ResourceBlock.insert_all!(records.map { |r| r.merge(project_id: @project.id) }) if records.any?
      end
    end
  end

  def block(repository, environment, block_address)
    blocks.dig(repository, environment, block_address)
  end

  def block_addresses(repository, environment)
    state_scope.managed.where(repository: repository, environment: environment)
               .distinct.order(:block_address).pluck(:block_address)
  end

  def environments(repository)
    state_scope.where(repository: repository).distinct.order(:environment).pluck(:environment)
  end

  def owners(arn)
    state_scope.managed.where(arn: arn).or(state_scope.managed.where(resource_id: arn))
               .map { |record| with_commits(state_hash(record)) }
  end

  def resources(repository)
    state_scope.managed.where(repository: repository).order(:environment, :address)
               .map { |record| with_commits(state_hash(record)) }
  end

  def timeline(repository, environment, block_address)
    commits.dig(repository, environment, block_address) || []
  end

  def inventory
    inventory_scope.order(:service, :arn, :account).map do |item|
      item.attributes.slice("account", "arn", "service", "resource_type", "region", "tags", "details")
    end
  end

  def state_rows(include_data: false)
    scope = include_data ? state_scope : state_scope.managed
    scope.order(:repository, :environment, :address).map { |record| with_commits(state_hash(record)) }
  end

  def state_identifiers
    state_scope.managed.pluck(:arn, :resource_id, :repository).map do |arn, id, repo|
      { "arn" => arn, "resource_id" => id, "repository" => repo }
    end
  end

  def set_meta(key, value)
    @project.set_setting(key, value)
  end

  def meta(key)
    @project.setting(key)
  end

  def close; end

  private

  def state_scope = StateResource.where(project: @project)
  def inventory_scope = InventoryItem.where(project: @project)
  def commit_scope = ResourceCommit.where(project: @project)
  def block_scope = ResourceBlock.where(project: @project)

  def state_record(account, state_key, row)
    { account: account, state_key: state_key, repository: row[:repository], environment: row[:environment],
      address: row[:address], block_address: Tether::Store.block_address(row[:address]), tf_type: row[:type],
      resource_id: row[:resource_id], arn: row[:arn], tags: row[:tags] || {}, mode: row[:mode] || "managed",
      tf_attributes: Tether::HostedStateAttributes.project(row[:attributes] || {}, type: row[:type]) }
  end

  def state_hash(record)
    record.attributes.except("id", "project_id", "tf_type", "tf_attributes")
          .merge("type" => record.tf_type, "attributes" => record.tf_attributes)
  end

  def with_commits(row)
    list = timeline(row["repository"], row["environment"], row["block_address"])
    row.merge("last_modified" => list.first, "created" => list.last, "timeline" => list,
              "block" => block(row["repository"], row["environment"], row["block_address"]))
  end

  # Commits and blocks are read once per store, since every row asks for them.
  def commits
    @commits ||= commit_scope.order(authored_at: :desc).each_with_object({}) do |c, index|
      list = ((index[c.repository] ||= {})[c.environment] ||= {})[c.block_address] ||= []
      list << c.attributes.slice("sha", "authored_at", "author", "subject")
    end
  end

  def blocks
    @blocks ||= block_scope.all.each_with_object({}) do |b, index|
      ((index[b.repository] ||= {})[b.environment] ||= {})[b.block_address] = b.attributes.except("id", "project_id")
    end
  end
end
