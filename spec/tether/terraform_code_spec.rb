# frozen_string_literal: true

require "spec_helper"

RSpec.describe Tether::TerraformCode do
  let(:code) do
    <<~HCL
      # queues
      resource "aws_sqs_queue" "orders" {
        name = "shop-orders" # the main queue
        tags = {
          Name        = "shop-orders"
          environment = var.environment
        }
      }

      resource "aws_s3_bucket" "assets" {
        bucket = "${var.environment}-shop-assets"
        policy = <<-EOT
          { "Statement": [] }
        EOT
      }

      resource "aws_iam_role" "workers" {
        for_each = toset(["a", "b"])
        name     = "shop-${each.key}"
        lifecycle {
          name = "ignored"
        }
      }
    HCL
  end

  let(:blocks) { described_class.blocks("infra/main.tf" => code) }

  it "finds each resource block with its lines" do
    expect(blocks.map(&:address)).to eq(%w[aws_sqs_queue.orders aws_s3_bucket.assets aws_iam_role.workers])
    expect(blocks.first).to have_attributes(path: "infra/main.tf", first_line: 2, last_line: 8)
  end

  it "reads literal arguments and tags, and skips expressions" do
    queue = blocks.first
    expect(queue.arguments["name"].text).to eq("shop-orders")
    expect(queue.tags.keys).to eq(["Name"])
  end

  it "keeps the literal parts of interpolated strings as a pattern" do
    bucket = blocks[1].arguments["bucket"]
    expect(bucket.match?("uat-shop-assets")).to be(true)
    expect(bucket.match?("shop-assets")).to be(false)
  end

  context "with locals and a local module" do
    let(:files) do
      {
        "infra/locals.tf" => <<~HCL,
          locals {
            name        = "shop"
            name_suffix = var.env == "production" ? "" : "-${var.env}"
            worker_role = "worker"
            tags = {
              team = "core"
            }
          }
        HCL
        "infra/main.tf" => <<~HCL,
          resource "aws_ecr_repository" "repo" {
            name = lower("${local.name}${local.name_suffix}")
            tags = merge(
              {
                Name = "SHOP"
              },
              local.tags,
            )
          }

          module "worker_task" {
            source = "./modules/task"
            role   = local.worker_role
          }
        HCL
        "infra/modules/task/locals.tf" => "../../locals.tf",
        "infra/modules/task/variables.tf" => <<~HCL,
          variable "role" {}
          variable "cpu" { default = 256 }
        HCL
        "infra/modules/task/main.tf" => <<~HCL
          locals {
            family_name = "${local.name}-${var.role}${local.name_suffix}"
          }

          resource "aws_ecs_task_definition" "default" {
            family = local.family_name
            cpu    = var.cpu
          }
        HCL
      }
    end

    let(:blocks) { described_class.blocks(files).to_h { |block| [block.address, block] } }

    it "resolves locals, functions and both sides of a conditional" do
      name = blocks.fetch("aws_ecr_repository.repo").arguments["name"]
      expect(%w[shop shop-develop shop-uat].map { |n| name.match?(n) }).to all(be(true))
      expect(name.match?("Shop-develop")).to be(false)
    end

    it "reads literal tags inside merge" do
      expect(blocks.fetch("aws_ecr_repository.repo").tags.transform_values(&:text)).to eq("Name" => "SHOP")
    end

    it "reads a local module once per call, with the call's arguments and the module's defaults" do
      task = blocks.fetch("module.worker_task.aws_ecs_task_definition.default")
      expect(task).to have_attributes(path: "infra/modules/task/main.tf", first_line: 5, last_line: 8)
      expect(task.arguments["family"].match?("shop-worker-develop")).to be(true)
      expect(task.arguments["family"].match?("shop-web-develop")).to be(false)
      expect(task.arguments["cpu"].text).to eq("256")
    end
  end

  it "marks blocks that make several resources, and ignores nested blocks" do
    role = blocks.last
    expect(role.repeated).to be(true)
    expect(role.arguments["name"].match?("shop-a")).to be(true)
  end
end
