# frozen_string_literal: true

require "sqlite3"

# Copies an index the command-line tool wrote (tether.db) into a project,
# so a scan run on a laptop shows up in the app. Accounts and repositories
# must already exist in the project under the same names.
class CliIndexImport
  def initialize(project, path)
    @project = project
    @db = SQLite3::Database.new(path, readonly: true, results_as_hash: true)
    @store = IndexStore.new(project)
  end

  def run
    counts = { state: import_state, inventory: import_inventory, commits: import_commits, blocks: import_blocks }
    @db.execute("SELECT key, value FROM meta").each { |row| @store.set_meta(row["key"], row["value"]) }
    counts
  end

  private

  def rows(sql)
    @db.execute(sql).map { |row| row.transform_keys(&:to_sym) }
  end

  def json(text)
    JSON.parse(text.to_s.presence || "{}")
  end

  def import_state
    list = rows("SELECT * FROM state_resources")
    list.group_by { |r| r.values_at(:account, :state_key) }.each do |(account, key), group|
      @store.replace_state(account, key, group.map do |r|
        r.except(:account, :state_key, :block_address).merge(tags: json(r[:tags]), attributes: json(r[:attributes]))
      end)
    end
    list.size
  end

  def import_inventory
    list = rows("SELECT * FROM inventory")
    list.group_by { |r| r[:account] }.each do |account, group|
      @store.replace_inventory(account, group.map { |r| r.merge(tags: json(r[:tags]), details: json(r[:details])) })
    end
    list.size
  end

  def import_commits
    list = rows("SELECT * FROM resource_commits")
    list.group_by { |r| r.values_at(:repository, :environment) }.each do |(repository, environment), group|
      @store.replace_history(repository, environment, group)
    end
    list.size
  end

  def import_blocks
    return 0 unless @db.get_first_value("SELECT count(*) FROM sqlite_master WHERE name = 'resource_blocks'").positive?

    list = rows("SELECT * FROM resource_blocks")
    list.group_by { |r| r.values_at(:repository, :environment) }.each do |(repository, environment), group|
      @store.replace_blocks(repository, environment, group.map { |r| r.except(:repository, :environment) })
    end
    list.size
  end
end
