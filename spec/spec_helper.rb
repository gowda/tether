# frozen_string_literal: true

require "tmpdir"
require_relative "../lib/tether"

module SpecHelpers
  def read_fixture(name)
    File.read(File.join(__dir__, "fixtures", name))
  end

  def tmp_dir
    @tmp_dir ||= Dir.mktmpdir("tether-spec")
  end

  def config_data(extra = {})
    {
      "database" => File.join(tmp_dir, "tether.db"),
      "accounts" => {
        "develop" => { "id" => "111111111111", "region" => "us-east-1", "state_bucket" => "example-state" }
      },
      "repositories" => {
        "shop" => { "path" => File.join(tmp_dir, "shop"), "terraform_dir" => "infra",
                    "branches" => { "develop" => "develop", "uat" => "uat" } }
      }
    }.merge(extra)
  end
end

RSpec.configure do |config|
  config.include SpecHelpers
  config.disable_monkey_patching!
  config.order = :random
  config.after { FileUtils.rm_rf(@tmp_dir) if @tmp_dir }
end
