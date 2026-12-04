# frozen_string_literal: true

RSpec.describe Tether::Catalog do
  let(:store) { Tether::Store.new(File.join(tmp_dir, "tether.db")) }
  let(:config) { Tether::Config.new(config_data) }
  let(:categories) { Tether::Categories.load(File.join(__dir__, "..", "fixtures", "categories.yml")) }

  subject(:catalog) { described_class.new(store: store, categories: categories) }

  before do
    Tether::Collectors::State.new(config: config, store: store, s3_client: nil)
                             .load(config.account("develop"), "shop.tfstate", read_fixture("shop.tfstate"))
    discovery = Tether::Discovery.read(File.join(__dir__, "..", "fixtures", "discovery.json"))
    store.replace_inventory("develop", discovery.resources.map { |r| r.transform_keys(&:to_sym) })
  end

  def tab(name)
    catalog.tabs.fetch(name).map(&:name).sort
  end

  it "orders tabs: repositories, manual categories, Uncategorized, Hidden" do
    expect(catalog.tabs.keys).to eq(%w[shop cache Uncategorized Hidden])
  end

  it "puts resources in state under their repository, matched by ARN or by id" do
    expect(tab("shop")).to eq(%w[sg-0def shop-orders web])
  end

  it "puts each repository resource in both application tabs without duplicating it" do
    applications = { "shop" => %w[checkout storefront] }
    linked = described_class.new(store: store, categories: categories, applications: applications)
    expect(linked.tabs.fetch("storefront").map(&:name).sort).to eq(%w[sg-0def shop-orders web])
    expect(linked.tabs.fetch("checkout")).to eq(linked.tabs.fetch("storefront"))
    expect(linked.items.size).to eq(catalog.items.size)
    expect(linked.tabs).not_to have_key("shop")
  end

  it "prefers exact ARNs and limits short-ID matches to the inventory account and ARN location" do
    exact = "arn:aws:ec2:us-east-1:111111111111:security-group/sg-0abc"
    fallback = "arn:aws:ec2:us-east-1:111111111111:security-group/sg-extra"
    inventory = [exact, fallback].map do |arn|
      { arn: arn, region: "us-east-1", resource_type: "ec2:security-group", service: "ec2" }
    end
    store.replace_inventory("develop", inventory)
    base = { repository: "extra", environment: "develop", type: "aws_security_group", resource_id: "sg-extra" }
    rows = [
      base.merge(address: "aws_security_group.exact_id", resource_id: "sg-0abc"),
      base.merge(address: "aws_security_group.fallback"),
      base.merge(address: "aws_security_group.west", arn: fallback.sub("us-east-1", "us-west-2"))
    ]
    store.replace_state("develop", "extra.tfstate", rows)
    store.replace_state("other", "other.tfstate", [base.merge(address: "aws_security_group.other")])

    found = catalog.items.select(&:discovered).to_h { |item| [item.arn, item] }
    expect(found.fetch(exact).state.map { |row| row["repository"] }).to eq(%w[shop extra])
    expect(found.fetch(fallback).state.map { |row| row["address"] }).to eq(["aws_security_group.fallback"])
  end

  {
    "aws_sfn_state_machine" => ["states", "stateMachine:fixture"],
    "aws_efs_file_system" => ["elasticfilesystem", "file-system/fs-fixture"],
    "aws_opensearch_domain" => ["es", "domain/fixture"],
    "aws_kinesis_firehose_delivery_stream" => ["firehose", "deliverystream/fixture"],
    "aws_cognito_user_pool" => ["cognito-idp", "userpool/fixture"],
    "aws_launch_template" => ["ec2", "launch-template/lt-fixture"],
    "aws_ebs_volume" => ["ec2", "volume/vol-fixture"]
  }.each do |type, (service, resource)|
    it "joins #{type} state to a discovered resource by exact ARN" do
      arn = "arn:aws:#{service}:us-east-1:111111111111:#{resource}"
      store.replace_inventory("develop", [{ arn: arn, service: service, resource_type: "#{service}:fixture" }])
      row = { repository: "fixture", environment: "develop", address: "#{type}.fixture", type: type, arn: arn }
      store.replace_state("develop", "fixture.tfstate", [row])

      expect(catalog.items.select { |item| item.arn == arn })
        .to contain_exactly(have_attributes(discovered: true, source: :terraform))
    end
  end

  it "keeps a discovered queue and a state target that points to it under distinct keys" do
    arn = "arn:aws:sqs:us-east-1:111111111111:fixture"
    store.replace_inventory("develop", [{ arn: arn, service: "sqs", resource_type: "sqs:queue" }])
    type = "aws_cloudwatch_event_target"
    row = { repository: "fixture", environment: "develop", address: "#{type}.fixture", type: type, arn: arn }
    store.replace_state("develop", "targets.tfstate", [row])

    queue, target = catalog.items.select { |item| item.arn == arn }.sort_by { |item| item.discovered ? 0 : 1 }
    expect(queue).to have_attributes(discovered: true, key: arn, state: [])
    expect(target).to have_attributes(discovered: false, resource_type: type)
    expect(target.key).not_to eq(arn)
  end

  it "keeps the state machine ARN and separates event targets that share it" do
    arn = "arn:aws:states:us-east-1:111111111111:stateMachine:fixture"
    base = { repository: "fixture", environment: "develop", arn: arn }
    machine = base.merge(type: "aws_sfn_state_machine", address: "aws_sfn_state_machine.fixture")
    targets = %w[first second].map do |name|
      base.merge(type: "aws_cloudwatch_event_target", address: "aws_cloudwatch_event_target.#{name}")
    end
    store.replace_state("develop", "fixture.tfstate", [machine, *targets])

    items = catalog.items.select { |item| item.arn == arn }
    target_keys = targets.map { |row| JSON.generate(["fixture", "develop", "develop", row.fetch(:address)]) }
    expect(items.map(&:key)).to contain_exactly(arn, *target_keys)
    expect(items.find { |item| item.key == arn }.resource_type).to eq("aws_sfn_state_machine")
  end

  it "keeps distinct keys for two discoveries of the same ARN without state" do
    arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
    inventory = %w[develop other].map do |account|
      { "account" => account, "arn" => arn, "service" => "iam", "resource_type" => "iam:policy", "tags" => {} }
    end
    allow(store).to receive(:inventory).and_return(inventory)

    items = catalog.tabs.values.flatten.select(&:discovered)
    expect(items.map(&:key)).to contain_exactly(arn, JSON.generate(["other", arn]))
  end

  it "assigns ARN-less IAM state to the matching resource type" do
    prefix = "arn:aws:iam::111111111111:"
    inventory = %w[user role].map do |type|
      { arn: "#{prefix}#{type}/worker", resource_type: "iam:#{type}", service: "iam" }
    end
    store.replace_inventory("develop", inventory)
    base = { repository: "iam", environment: "develop", resource_id: "worker" }
    store.replace_state("develop", "iam.tfstate", [
                          base.merge(address: "aws_iam_user_login_profile.worker", type: "aws_iam_user_login_profile"),
                          base.merge(address: "role.worker", type: "aws_iam_role", arn: "#{prefix}role/worker:*"),
                          base.merge(address: "policy.worker", type: "aws_iam_policy", arn: "#{prefix}policy/worker")
                        ])

    found = catalog.items.select(&:discovered).to_h { |item| [item.arn, item] }
    user, role = found.values_at("#{prefix}user/worker", "#{prefix}role/worker")
    expect(user.state.map { |row| row["type"] }).to eq(["aws_iam_user_login_profile"])
    expect(role.state.map { |row| row["type"] }).to eq(["aws_iam_role"])
  end

  it "joins an S3 bucket's ARN-less parts only within its own account" do
    bucket = "fixture-bucket"
    arn = "arn:aws:s3:::#{bucket}"
    store.replace_inventory("develop", [{ arn: arn, resource_type: "s3:bucket", service: "s3" }])
    types = %w[aws_s3_bucket aws_s3_bucket_policy aws_s3_bucket_versioning aws_s3_bucket_public_access_block]
    base = { repository: "buckets", environment: "develop", resource_id: bucket }
    rows = types.map { |type| base.merge(type: type, address: "#{type}.fixture") }
    rows.first[:arn] = arn
    distinct = rows.last.merge(address: "aws_s3_bucket_public_access_block.distinct", arn: "arn:aws:s3:::distinct")
    store.replace_state("develop", "buckets.tfstate", rows + [distinct])
    store.replace_state("other", "other.tfstate", [rows[1]])

    items = catalog.tabs.fetch("buckets")
    bucket_items = items.reject { |item| item.arn == distinct[:arn] || item.state.first["account"] == "other" }
    expect(bucket_items.map(&:arn)).to eq([arn])
    expect(bucket_items.first.state.map { |row| [row["account"], row["type"]] })
      .to contain_exactly(*types.map { |type| ["develop", type] })
    expect(items.any? { |item| item.state.any? { |row| row["account"] == "other" } }).to be(true)
  end

  it "keeps unqualified state addresses separate by account and environment" do
    base = { repository: "extra", type: "aws_security_group", address: "aws_security_group.example",
             resource_id: "sg-isolated" }
    store.replace_state("develop", "extra.tfstate", [base.merge(environment: "develop")])
    store.replace_state("develop", "extra-qa.tfstate", [base.merge(environment: "qa")])
    store.replace_state("other", "other.tfstate", [base.merge(environment: "develop")])

    items = catalog.items.select { |item| item.arn == "sg-isolated" }
    expect(items.map { |item| item.state.fetch(0).values_at("account", "environment") })
      .to contain_exactly(%w[develop develop], %w[develop qa], %w[other develop])
  end

  it "keeps a state resource that discovery did not see" do
    item = catalog.tabs.fetch("shop").find { |i| i.name == "sg-0def" }
    expect(item.discovered).to be(false)
    expect(item.service).to eq("ec2")
  end

  it "places an uncategorized part where its owner went" do
    owner = catalog.tabs.fetch("shop").find { |i| i.name == "web" }
    part = catalog.tabs.fetch("Uncategorized").find { |i| i.name == "shop-web:8" }
    relations = Struct.new(:owners_of) { def owners(arn) = owners_of.fetch(arn, []) }.new({ part.arn => [owner.arn] })
    item = described_class.new(store: store, categories: categories, relations: relations,
                               applications: { "shop" => %w[checkout storefront] }).items
                          .find { |i| i.arn == part.arn }
    expect([item.categories, item.source, item.reason]).to eq([%w[checkout storefront], :owned, "part of web"])
  end

  it "applies categories.yml before Uncategorized" do
    expect(tab("cache")).to eq(%w[cache-alerts])
  end

  it "leaves the rest in Uncategorized and hides AWS-created resources" do
    expect(tab("Uncategorized")).to eq(%w[restapis/abc123 shop-exports-old shop-orders-uat shop-web:8])
    expect(tab("Hidden")).to eq(%w[eni-1 shop-web:7])
  end

  it "says why a resource is hidden" do
    reasons = catalog.tabs.fetch("Hidden").to_h { |item| [item.name, item.reason] }
    expect(reasons).to eq("eni-1" => "network interface attached by a service",
                          "shop-web:7" => "older revision of a task definition")
  end

  it "suggests categories from the managed_by tags of Uncategorized" do
    expect(catalog.suggestions.map(&:to_h)).to eq([{ category: "shop", value: "shop/infra", total: 1 }])
    expect(catalog.suggestions_yaml).to eq("categories:\n  shop:\n    - tags: { managed_by: shop/infra }\n")
  end

  context "when a rule names a repository" do
    let(:categories) do
      Tether::Categories.new("categories" => { "shop" => [{ "tags" => { "managed_by" => "shop/infra" } }] })
    end

    it "joins the repository tab next to the resources in state" do
      expect(catalog.tabs.keys.first).to eq("shop")
      expect(catalog.tabs.fetch("shop").map(&:source).tally).to eq(terraform: 3, manual: 1)
    end
  end
end
