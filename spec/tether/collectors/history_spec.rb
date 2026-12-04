# frozen_string_literal: true

RSpec.describe Tether::Collectors::History do
  let(:config) { Tether::Config.new(config_data) }
  let(:store) { Tether::Store.new(config.database) }
  let(:repository) { config.repository("shop") }
  let(:repo) { repository.path }

  def git(*args)
    output, status = Open3.capture2e("git", "-C", repo, *args)
    raise output unless status.success?

    output
  end

  def commit(path, content, message, date)
    full = File.join(repo, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
    git("add", path)
    env_date = "#{date}T10:00:00+00:00"
    git("-c", "user.name=Ada", "-c", "user.email=ada@example.com", "commit", "-q", "-m", message,
        "--date", env_date)
  end

  before do
    FileUtils.mkdir_p(repo)
    git("init", "-q", "-b", "develop")
    commit("infra/main.tf", <<~TF, "Add orders queue", "2026-01-05")
      resource "aws_sqs_queue" "orders" {
        name = "shop-orders"
      }

      module "web" {
        source = "./modules/web"
      }
    TF
    commit("infra/modules/web/main.tf", <<~TF, "Add web security group", "2026-02-10")
      resource "aws_security_group" "this" {
        name = "web"
      }
    TF
    commit("infra/main.tf", <<~TF, "Keep orders for four days", "2026-03-15")
      resource "aws_sqs_queue" "orders" {
        name                      = "shop-orders"
        message_retention_seconds = 345600
      }

      module "web" {
        source = "./modules/web"
      }
    TF
    store.replace_state("develop", "shop.tfstate", [
                          { repository: "shop", environment: "develop", address: "aws_sqs_queue.orders",
                            type: "aws_sqs_queue", arn: "arn:aws:sqs:us-east-1:111111111111:shop-orders" },
                          { repository: "shop", environment: "develop",
                            address: 'module.web.aws_security_group.this["a"]',
                            type: "aws_security_group", resource_id: "sg-0abc" },
                          { repository: "shop", environment: "develop", address: "aws_s3_bucket.gone",
                            type: "aws_s3_bucket" }
                        ])
  end

  it "records the creating and the last-modifying commit of a root resource" do
    described_class.new(store: store).collect(repository)
    owner = store.owners("arn:aws:sqs:us-east-1:111111111111:shop-orders").first
    expect(owner["created"]["subject"]).to eq("Add orders queue")
    expect(owner["last_modified"]["subject"]).to eq("Keep orders for four days")
  end

  it "follows a local module to its resource block" do
    described_class.new(store: store).collect(repository)
    owner = store.owners("sg-0abc").first
    expect(owner["created"]["subject"]).to eq("Add web security group")
    expect(owner["created"]["author"]).to eq("Ada")
  end

  it "reports how many blocks it found per environment" do
    results = described_class.new(store: store).collect(repository)
    expect(results.map(&:to_h)).to eq([{ environment: "develop", branch: "develop", addresses: 3, located: 2 }])
  end

  it "locates a block by its line range" do
    location = described_class.new(store: store).locate(repository, "develop", "aws_sqs_queue.orders")
    expect(location.to_h).to include(path: "infra/main.tf", first_line: 1, last_line: 4)
    expect(location.code).to start_with(%(resource "aws_sqs_queue" "orders" {\n)).and end_with("}\n")
  end

  it "uses parsed resource and module blocks despite comments, strings, and heredocs" do
    commit("infra/aaa.tf", <<~TF, "Add parser fixtures", "2026-04-01")
      /*
      module "web" {
        source = "./missing"
      }
      resource "aws_sqs_queue" "orders" {
        name = "commented"
      }
      */
      resource "aws_sqs_queue" "fixture" {
        name = "/* literal }"
        policy = <<END-TEXT
        }
          END-TEXT
        /* } */ message_retention_seconds = 345600
      }
    TF

    history = described_class.new(store: store)
    expect(history.locate(repository, "develop", "module.web.aws_security_group.this").path)
      .to eq("infra/modules/web/main.tf")
    expect(history.locate(repository, "develop", "aws_sqs_queue.orders").path).to eq("infra/main.tf")
    fixture = history.locate(repository, "develop", "aws_sqs_queue.fixture")
    expect(fixture.code).to include('name = "/* literal }"', "message_retention_seconds").and end_with("}\n")
  end

  it "parses each file once per collection across resource and module lookups" do
    allow(Tether::TerraformCode::Source).to receive(:new).and_call_original
    history = described_class.new(store: store)

    history.collect(repository)
    expect(Tether::TerraformCode::Source).to have_received(:new).with("infra/main.tf", anything).once

    history.collect(repository)
    expect(Tether::TerraformCode::Source).to have_received(:new).with("infra/main.tf", anything).twice
  end

  it "reads line history from the captured revision when the branch moves during collection" do
    revision = git("rev-parse", "develop").strip
    history = described_class.new(store: store)
    moved = false
    allow(history).to receive(:locate).and_wrap_original do |locate, *args|
      location = locate.call(*args)
      unless moved
        file = File.join(repo, "infra/main.tf")
        commit("infra/main.tf", "# Inserted line\n#{File.read(file)}", "Move the queue", "2026-04-01")
        moved = true
      end
      location
    end

    history.collect(repository)

    owner = store.owners("arn:aws:sqs:us-east-1:111111111111:shop-orders").first
    expect(owner["last_modified"]).to include("sha" => revision, "subject" => "Keep orders for four days")
    expect(owner["block"]).to include("sha" => revision, "branch" => "develop")
  end

  it "keeps each block's place and code on the branch, for links and the view" do
    described_class.new(store: store).collect(repository)
    block = store.owners("sg-0abc").first["block"]
    expect(block).to include("path" => "infra/modules/web/main.tf", "first_line" => 1, "last_line" => 3,
                             "branch" => "develop", "sha" => git("rev-parse", "develop").strip)
    expect(block["code"]).to include(%(name = "web"))
  end
end
