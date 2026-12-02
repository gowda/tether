# frozen_string_literal: true

require "yaml"

module Tether
  # Reads tether.yml: the AWS accounts, their state buckets and the local
  # checkouts of the Terraform repositories.
  class Config
    Account = Struct.new(:name, :id, :profile, :region, :state_bucket, :view_arn, :environment, :state_environments,
                         keyword_init: true)
    Repository = Struct.new(:name, :path, :terraform_dir, :branches, :github, keyword_init: true)

    attr_reader :accounts, :repositories, :database, :categories_path

    def self.load(path)
      raise Error, "config file not found: #{path}" unless File.exist?(path)

      new(YAML.safe_load_file(path), base_dir: File.dirname(File.expand_path(path)))
    end

    def initialize(data, base_dir: Dir.pwd)
      @base_dir = base_dir
      @database = File.expand_path(data.fetch("database", "tether.db"), base_dir)
      @accounts = data.fetch("accounts", {}).map { |name, attrs| build_account(name, attrs) }
      @repositories = data.fetch("repositories", {}).map { |name, attrs| build_repository(name, attrs) }
      @state_keys = data.fetch("state_keys", {})
      @categories_path = File.expand_path(data.fetch("categories", "categories.yml"), base_dir)
    end

    def account(name)
      accounts.find { |a| a.name == name } || raise(Error, "unknown account: #{name}")
    end

    def account_by_id(id)
      accounts.find { |a| a.id == id.to_s }
    end

    def repository(name)
      repositories.find { |r| r.name == name }
    end

    # Maps a state object key to the repository that owns it. An explicit entry
    # under state_keys wins; otherwise the file name without .tfstate is the
    # repository name, as in "uat/shop.tfstate".
    def repository_for_state_key(key)
      @state_keys.fetch(key) { File.basename(key, ".tfstate") }
    end

    # The environment of a state object, or nil when nothing names one. An
    # entry under the account's state_environments wins, then a leading
    # directory that names a branch environment ("uat/x.tfstate"), then the
    # environment of the account.
    def environment_for_state_key(key, account)
      account.state_environments.fetch(key) do
        prefix = key.include?("/") ? key.split("/").first : nil
        known = repositories.flat_map { |r| r.branches.keys }.uniq
        prefix && known.include?(prefix) ? prefix : account.environment
      end
    end

    private

    def build_account(name, attrs)
      Account.new(
        name: name,
        id: attrs.fetch("id").to_s,
        profile: attrs["profile"],
        region: attrs.fetch("region", "us-east-1"),
        state_bucket: attrs["state_bucket"],
        view_arn: attrs["resource_explorer_view"],
        environment: attrs.fetch("environment", name),
        state_environments: attrs.fetch("state_environments", nil) || {}
      )
    end

    def build_repository(name, attrs)
      Repository.new(
        name: name,
        path: File.expand_path(attrs.fetch("path"), @base_dir),
        terraform_dir: attrs.fetch("terraform_dir", "."),
        branches: attrs.fetch("branches", {}),
        github: attrs["github"]
      )
    end
  end
end
