# frozen_string_literal: true

require "sqlite3"

RSpec.describe Tether::Store do
  it "adds new columns to an index written by an earlier version" do
    path = File.join(tmp_dir, "old.db")
    db = SQLite3::Database.new(path)
    db.execute("CREATE TABLE state_resources (account TEXT, state_key TEXT, repository TEXT, environment TEXT, " \
               "address TEXT, block_address TEXT, type TEXT, resource_id TEXT, arn TEXT, tags TEXT)")
    db.execute("INSERT INTO state_resources VALUES ('develop', 'shop.tfstate', 'shop', 'develop', " \
               "'aws_sqs_queue.orders', 'aws_sqs_queue.orders', 'aws_sqs_queue', 'q', 'arn:q', '{}')")
    db.close
    rows = described_class.new(path).state_rows
    expect(rows.map { |r| [r["mode"], r["attributes"]] }).to eq([["managed", {}]])
  end
end
