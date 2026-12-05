# frozen_string_literal: true

RSpec.describe Tether::Store do
  it "upgrades a legacy index and refreshes or removes only the requested account's inventory" do
    path = File.join(tmp_dir, "legacy.db")
    arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
    row = { arn: arn, service: "iam", resource_type: "iam:policy" }
    legacy = described_class.new(path)
    legacy.replace_inventory("first", [row])
    legacy.close
    SQLite3::Database.new(path) do |db|
      db.execute("DROP INDEX inventory_account_arn")
      db.execute("CREATE UNIQUE INDEX inventory_arn ON inventory (arn)")
    end

    store = described_class.new(path)
    store.replace_inventory("second", [row])
    store.replace_inventory("first", [row.merge(tags: { "Name" => "refreshed" })])
    expected = [["first", arn, { "Name" => "refreshed" }], ["second", arn, {}]]
    expect(store.inventory.map { |entry| entry.values_at("account", "arn", "tags") }).to eq(expected)

    store.replace_inventory("first", [])
    expect(store.inventory.map { |entry| entry.values_at("account", "arn") }).to eq([["second", arn]])
  ensure
    store&.close
  end
end
