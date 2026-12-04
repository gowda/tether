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
