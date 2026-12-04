# frozen_string_literal: true

require "json"
require "sqlite3"

module Tether
  # The resource index: one SQLite file that joins Terraform state, AWS
  # inventory and git history.
  class Store
    SCHEMA = <<~SQL
      CREATE TABLE IF NOT EXISTS state_resources (
        account TEXT NOT NULL, state_key TEXT NOT NULL, repository TEXT NOT NULL,
        environment TEXT NOT NULL, address TEXT NOT NULL, block_address TEXT NOT NULL,
        type TEXT NOT NULL, resource_id TEXT, arn TEXT, tags TEXT NOT NULL DEFAULT '{}',
        mode TEXT NOT NULL DEFAULT 'managed', attributes TEXT NOT NULL DEFAULT '{}'
      );
      CREATE INDEX IF NOT EXISTS state_resources_arn ON state_resources (arn);
      CREATE INDEX IF NOT EXISTS state_resources_id ON state_resources (resource_id);
      CREATE TABLE IF NOT EXISTS inventory (
        account TEXT NOT NULL, arn TEXT NOT NULL, service TEXT, resource_type TEXT,
        region TEXT, tags TEXT NOT NULL DEFAULT '{}', details TEXT NOT NULL DEFAULT '{}'
      );
      CREATE UNIQUE INDEX IF NOT EXISTS inventory_account_arn ON inventory (account, arn);
      CREATE TABLE IF NOT EXISTS resource_commits (
        repository TEXT NOT NULL, environment TEXT NOT NULL, branch TEXT NOT NULL,
        block_address TEXT NOT NULL, sha TEXT NOT NULL, authored_at TEXT NOT NULL,
        author TEXT NOT NULL, subject TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS resource_blocks (
        repository TEXT NOT NULL, environment TEXT NOT NULL, block_address TEXT NOT NULL, branch TEXT NOT NULL,
        sha TEXT NOT NULL, path TEXT NOT NULL, first_line INTEGER NOT NULL, last_line INTEGER NOT NULL,
        code TEXT NOT NULL, PRIMARY KEY (repository, environment, block_address)
      );
      CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS resource_commits_block
        ON resource_commits (repository, environment, block_address);
    SQL

    COMMIT_COLUMNS = %w[sha authored_at author subject].freeze

    # Columns added after the first release. An index written by an earlier
    # version gains them; reload state to fill them.
    ADDED_COLUMNS = {
      "state_resources" => { "mode" => "TEXT NOT NULL DEFAULT 'managed'",
                             "attributes" => "TEXT NOT NULL DEFAULT '{}'" },
      "inventory" => { "details" => "TEXT NOT NULL DEFAULT '{}'" }
    }.freeze

    def initialize(path)
      @db = SQLite3::Database.new(path)
      @db.results_as_hash = true
      transaction do
        @db.execute_batch(SCHEMA)
        @db.execute("DROP INDEX IF EXISTS inventory_arn")
        upgrade
      end
    end

    # Strips every index key: module.web[0].aws_lb.this["a"] -> module.web.aws_lb.this
    def self.block_address(address)
      address.gsub(/\[[^\]]*\]/, "")
    end

    def replace_state(account, state_key, rows)
      transaction do
        @db.execute("DELETE FROM state_resources WHERE account = ? AND state_key = ?", [account, state_key])
        rows.each do |row|
          @db.execute(
            "INSERT INTO state_resources (account, state_key, repository, environment, address, block_address, " \
            "type, resource_id, arn, tags, mode, attributes) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            [account, state_key, row[:repository], row[:environment], row[:address],
             self.class.block_address(row[:address]), row[:type], row[:resource_id], row[:arn],
             JSON.generate(row[:tags] || {}), row[:mode] || "managed", JSON.generate(row[:attributes] || {})]
          )
        end
      end
    end

    # Drops the rows of state files that no longer exist in the bucket.
    def prune_state(account, keep_keys)
      placeholders = (["?"] * keep_keys.size).join(", ")
      condition = keep_keys.empty? ? "" : " AND state_key NOT IN (#{placeholders})"
      @db.execute("DELETE FROM state_resources WHERE account = ?#{condition}", [account, *keep_keys])
    end

    def replace_inventory(account, rows)
      transaction do
        @db.execute("DELETE FROM inventory WHERE account = ?", [account])
        rows.each do |row|
          @db.execute(
            "INSERT OR REPLACE INTO inventory (account, arn, service, resource_type, region, tags, details) " \
            "VALUES (?, ?, ?, ?, ?, ?, ?)",
            [account, row[:arn], row[:service], row[:resource_type], row[:region], JSON.generate(row[:tags] || {}),
             JSON.generate(row[:details] || {})]
          )
        end
      end
    end

    def replace_history(repository, environment, rows)
      transaction do
        @db.execute("DELETE FROM resource_commits WHERE repository = ? AND environment = ?", [repository, environment])
        rows.each do |row|
          @db.execute(
            "INSERT INTO resource_commits " \
            "(repository, environment, branch, block_address, sha, authored_at, author, subject) " \
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            [repository, environment, row[:branch], row[:block_address], *row.values_at(*COMMIT_COLUMNS.map(&:to_sym))]
          )
        end
      end
    end

    # Where each resource block is on the release branch, and its code there.
    def replace_blocks(repository, environment, rows)
      transaction do
        @db.execute("DELETE FROM resource_blocks WHERE repository = ? AND environment = ?", [repository, environment])
        rows.each do |row|
          @db.execute(
            "INSERT INTO resource_blocks (repository, environment, block_address, branch, sha, path, first_line, " \
            "last_line, code) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            [repository, environment, *row.values_at(:block_address, :branch, :sha, :path, :first_line, :last_line,
                                                     :code)]
          )
        end
      end
    end

    def block(repository, environment, block_address)
      @db.get_first_row(
        "SELECT * FROM resource_blocks WHERE repository = ? AND environment = ? AND block_address = ?",
        [repository, environment, block_address]
      )
    end

    # Every block address of a repository and environment, for the history collector.
    def block_addresses(repository, environment)
      @db.execute(
        "SELECT DISTINCT block_address FROM state_resources " \
        "WHERE repository = ? AND environment = ? AND mode = 'managed' ORDER BY 1",
        [repository, environment]
      ).map { |r| r["block_address"] }
    end

    def environments(repository)
      @db.execute("SELECT DISTINCT environment FROM state_resources WHERE repository = ? ORDER BY 1", [repository])
         .map { |r| r["environment"] }
    end

    # The state entries that own an ARN, each with its creating and
    # last-modifying commit.
    def owners(arn)
      sql = "SELECT * FROM state_resources WHERE mode = 'managed' AND (arn = ? OR resource_id = ?)"
      @db.execute(sql, [arn, arn]).map { |r| with_commits(r) }
    end

    def resources(repository)
      sql = "SELECT * FROM state_resources WHERE repository = ? AND mode = 'managed' ORDER BY environment, address"
      @db.execute(sql, [repository]).map { |r| with_commits(r) }
    end

    def timeline(repository, environment, block_address)
      @db.execute(
        "SELECT sha, authored_at, author, subject FROM resource_commits " \
        "WHERE repository = ? AND environment = ? AND block_address = ? ORDER BY authored_at DESC",
        [repository, environment, block_address]
      )
    end

    def inventory
      @db.execute("SELECT * FROM inventory ORDER BY service, arn, account").map do |r|
        r.merge("tags" => JSON.parse(r["tags"]), "details" => JSON.parse(r["details"]))
      end
    end

    # Managed resources with their commits; data sources only with
    # include_data, for reading how resources connect.
    def state_rows(include_data: false)
      condition = include_data ? "" : " WHERE mode = 'managed'"
      @db.execute("SELECT * FROM state_resources#{condition} ORDER BY repository, environment, address").map do |r|
        with_commits(r).merge("tags" => JSON.parse(r["tags"]), "attributes" => JSON.parse(r["attributes"]))
      end
    end

    def set_meta(key, value)
      @db.execute("INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", [key, value.to_s])
    end

    def meta(key)
      @db.get_first_value("SELECT value FROM meta WHERE key = ?", [key])
    end

    def state_identifiers
      @db.execute("SELECT arn, resource_id, repository FROM state_resources WHERE mode = 'managed'")
    end

    def close
      @db.close
    end

    private

    def upgrade
      ADDED_COLUMNS.each do |table, columns|
        present = @db.execute("PRAGMA table_info(#{table})").map { |c| c["name"] }
        columns.each do |name, definition|
          @db.execute("ALTER TABLE #{table} ADD COLUMN #{name} #{definition}") unless present.include?(name)
        end
      end
    end

    def with_commits(row)
      commits = timeline(row["repository"], row["environment"], row["block_address"])
      row.merge("last_modified" => commits.first, "created" => commits.last, "timeline" => commits,
                "block" => block(row["repository"], row["environment"], row["block_address"]))
    end

    def transaction(&)
      @db.transaction(&)
    end
  end
end
