# frozen_string_literal: true

require "yaml"

RSpec.describe Tether::CLI do
  let(:config_path) { File.join(tmp_dir, "tether.yml") }
  let(:store) { Tether::Store.new(File.join(tmp_dir, "tether.db")) }

  def run(*args)
    output = StringIO.new
    $stdout = output
    described_class.start([*args, "--config", config_path])
    output.string
  ensure
    $stdout = STDOUT
  end

  before do
    File.write(config_path, YAML.dump(config_data))
    store.replace_state("develop", "shop.tfstate", [
                          { repository: "shop", environment: "develop", address: "aws_sqs_queue.orders",
                            type: "aws_sqs_queue", arn: "arn:aws:sqs:us-east-1:111111111111:shop-orders" }
                        ])
    store.replace_history("shop", "develop", [
                            { branch: "develop", block_address: "aws_sqs_queue.orders", sha: "a" * 40,
                              authored_at: "2026-01-05T10:00:00+00:00", author: "Ada", subject: "Add orders queue" },
                            { branch: "develop", block_address: "aws_sqs_queue.orders", sha: "b" * 40,
                              authored_at: "2026-03-15T10:00:00+00:00", author: "Ada",
                              subject: "Keep orders for four days" }
                          ])
    store.replace_blocks("shop", "develop", [
                           { block_address: "aws_sqs_queue.orders", branch: "develop", sha: "c" * 40,
                             path: "infra/main.tf", first_line: 3, last_line: 5,
                             code: %(resource "aws_sqs_queue" "orders" {\n  name = "shop-orders"\n}\n) }
                         ])
    store.replace_inventory("develop", [
                              { arn: "arn:aws:sqs:us-east-1:111111111111:shop-orders", service: "sqs",
                                resource_type: "sqs:queue", region: "us-east-1" },
                              { arn: "arn:aws:ec2:us-east-1:111111111111:network-interface/eni-1", service: "ec2",
                                resource_type: "ec2:network-interface", region: "us-east-1" },
                              { arn: "arn:aws:s3:::shop-exports-old", service: "s3", resource_type: "s3:bucket",
                                region: "us-east-1" }
                            ])
  end

  it "shows the owner of an ARN with its creating and last commit" do
    output = run("owner", "arn:aws:sqs:us-east-1:111111111111:shop-orders")
    expect(output).to include("shop  develop  aws_sqs_queue.orders")
    expect(output).to include("created:  aaaaaaaa 2026-01-05 Ada: Add orders queue")
    expect(output).to include("modified: bbbbbbbb 2026-03-15 Ada: Keep orders for four days")
  end

  it "says when nothing owns an ARN" do
    expect(run("owner", "arn:aws:s3:::nothing")).to include("No Terraform state owns arn:aws:s3:::nothing")
  end

  it "lists the timeline of a resource, newest first" do
    output = run("timeline", "aws_sqs_queue.orders", "--repository", "shop", "--environment", "develop")
    expect(output.lines.map { |l| l[0, 8] }).to eq(%w[bbbbbbbb aaaaaaaa])
  end

  it "shows each tab with its services, lists Uncategorized and folds Hidden" do
    output = run("console")
    expect(output).to match(/^shop \(1\)\n  sqs\s+1$/)
    expect(output).to include("Uncategorized (1)\n  arn:aws:s3:::shop-exports-old")
    expect(output).to include("Hidden (1)")
    expect(output).not_to include("network-interface/eni-1")
  end

  it "loads a local state file under its repository and environment" do
    path = File.join(tmp_dir, "uat-shop.tfstate")
    File.write(path, read_fixture("shop.tfstate"))
    output = run("load_state", path, "--account", "develop", "--key", "uat/shop.tfstate")
    expect(output).to include("Loaded 3 resources from uat/shop.tfstate for shop (uat)")
  end

  it "loads a discovery file for the account it names" do
    output = run("load_discovery", File.join(__dir__, "..", "fixtures", "discovery.json"))
    expect(output).to include("Loaded 9 resources for develop")
  end

  it "prints import blocks for a tab" do
    output = run("generate", "--category", "Uncategorized")
    expect(output).to include(%(to = aws_s3_bucket.shop_exports_old\n  id = "shop-exports-old"))
  end

  it "writes the read-only view" do
    out = File.join(tmp_dir, "view.html")
    run("report", "--out", out)
    html = File.read(out, encoding: "UTF-8")
    expect(html).to include("Uncategorized", "aws_sqs_queue.orders", "Add orders queue")
    expect(html).not_to match(/<form|method="post"/i)
  end

  it "shows a repository tab as cards with a details page each, and the plain list folded away" do
    out = File.join(tmp_dir, "view.html")
    run("report", "--out", out)
    html = File.read(out, encoding: "UTF-8")
    id = html[/<article class="card top" id="card-(r-\h+)"/, 1]
    expect(id).not_to be_nil
    expect(html).to include(%(<section class="detail" id="#{id}" hidden>), %(data-code="#{id}"),
                            "All 1 resources as a list")
  end

  it "loads running ECS tasks from discovery without listing them as uncategorized" do
    path = File.join(tmp_dir, "discovery.json")
    task = { "arn" => "arn:aws:ecs:us-east-1:111111111111:task/main/abc", "service" => "ecs",
             "resource_type" => "ecs:task", "region" => "us-east-1",
             "details" => { "group" => "service:shop-web", "last_status" => "RUNNING" } }
    File.write(path, JSON.generate("contract" => "tether.discovery/v1", "account_id" => "111111111111",
                                   "collected_at" => "2026-12-01T06:00:00Z", "resources" => [task]))
    run("load_discovery", path)
    expect(store.inventory.first["details"]).to include("group" => "service:shop-web")
    expect(run("console")).not_to include(task["arn"])
  end

  it "links each resource to its block on the branch and shows the code" do
    data = config_data
    data["repositories"]["shop"]["github"] = "example/shop"
    File.write(config_path, YAML.dump(data))
    out = File.join(tmp_dir, "view.html")
    run("report", "--out", out)
    html = File.read(out, encoding: "UTF-8")
    expect(html).to include("https://github.com/example/shop/blob/develop/infra/main.tf#L3-L5",
                            %(<span class="ln">4</span>  name = &quot;shop-orders&quot;))
  end
end
