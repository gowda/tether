# frozen_string_literal: true

require "thor"

module Tether
  class CLI < Thor
    SOURCES = %w[state history].freeze

    class_option :config, type: :string, default: "tether.yml", desc: "Path to tether.yml"

    def self.exit_on_failure?
      true
    end

    desc "collect SOURCE", "Refresh the index from one source: #{SOURCES.join(', ')}, or all"
    method_option :account, type: :string, desc: "Only this account (state, inventory)"
    method_option :repository, type: :string, desc: "Only this repository (history)"
    def collect(source)
      sources = source == "all" ? SOURCES : [source]
      raise Error, "unknown source: #{source}" unless (sources - SOURCES).empty?

      sources.each { |s| send(:"collect_#{s}") }
    end

    desc "discover", "List every resource of an account, and its running ECS tasks, into a discovery file"
    method_option :account, type: :string, required: true
    method_option :out, type: :string, desc: "Default: discovery-<account>.json"
    method_option :quiet, type: :boolean, default: false
    def discover
      account = config.account(options[:account])
      progress = discover_progress(account)
      discovery = Collectors::Discover.new(client: aws_resource_explorer(account), sts: aws_sts(account),
                                           account_id: account.id, progress: progress,
                                           ecs_tasks: Collectors::EcsTasks.new(clients: aws_ecs(account)))
                                      .collect(view_arn: account.view_arn)
      path = options[:out] || "discovery-#{account.name}.json"
      discovery.write(path)
      say("Wrote #{discovery.resources.size} resources to #{path}")
    end

    desc "load_discovery FILE", "Load a discovery file into the index"
    def load_discovery(path)
      discovery = Discovery.read(path)
      account = config.account_by_id(discovery.account_id)
      raise Error, "#{path}: account #{discovery.account_id} is not in #{options[:config]}" unless account

      store.replace_inventory(account.name, discovery.resources.map { |r| r.transform_keys(&:to_sym) })
      store.set_meta("discovery:#{account.id}", discovery.collected_at)
      say("Loaded #{discovery.resources.size} resources for #{account.name}")
    end

    desc "load_state FILE", "Load a local copy of a state file into the index"
    method_option :account, type: :string, required: true
    method_option :key, type: :string, desc: "Its key in the state bucket. Default: the file name"
    def load_state(path)
      account = config.account(options[:account])
      key = options[:key] || File.basename(path)
      collector = Collectors::State.new(config: config, store: store, s3_client: nil)
      count = collector.load(account, key, File.read(path, encoding: "UTF-8"))
      say("Loaded #{count} resources from #{key} for #{config.repository_for_state_key(key)} " \
          "(#{config.environment_for_state_key(key, account)})")
    end

    desc "report", "Write the read-only HTML view"
    method_option :out, type: :string, default: "tether.html"
    def report
      Report.new(catalog: catalog, config: config, store: store).write(options[:out])
      say("Wrote #{options[:out]}")
    end

    desc "generate", "Print Terraform import blocks for a category or for ARNs"
    method_option :category, type: :string, desc: "A tab of the view, such as Uncategorized"
    method_option :arn, type: :array, default: []
    def generate
      items = catalog.items.select do |item|
        item.discovered && (item.categories.include?(options[:category]) || options[:arn].include?(item.arn))
      end
      raise Error, "nothing selected: pass --category or --arn" if items.empty?

      importer = TerraformImport.new
      items.each do |item|
        block = importer.block("arn" => item.arn, "resource_type" => item.resource_type, "tags" => item.tags)
        say(block ? block.to_hcl : "# not supported yet: #{item.arn}\n")
      end
    end

    desc "owner ARN", "Show the Terraform resource that owns an ARN or id, with its commits"
    def owner(arn)
      rows = store.owners(arn)
      return say("No Terraform state owns #{arn}") if rows.empty?

      rows.each { |row| print_resource(row) }
    end

    desc "resources", "List the resources that a repository owns, with their commits"
    method_option :repository, type: :string, required: true
    def resources
      rows = store.resources(options[:repository])
      return say("No resources for #{options[:repository]}") if rows.empty?

      rows.each { |row| print_resource(row) }
    end

    desc "timeline ADDRESS", "List every commit that touched a resource block"
    method_option :repository, type: :string, required: true
    method_option :environment, type: :string, required: true
    def timeline(address)
      commits = store.timeline(options[:repository], options[:environment], Store.block_address(address))
      return say("No commits recorded for #{address}") if commits.empty?

      commits.each { |c| say(commit_line(c)) }
    end

    desc "console", "Show the services in use, grouped by tab"
    method_option :all, type: :boolean, default: false, desc: "Also list the resources of Uncategorized and Hidden"
    def console
      catalog.tabs.each do |name, items|
        say("#{name} (#{items.size})", :bold)
        print_tab(items)
      end
    end

    private

    def collect_state
      selected_accounts.each do |account|
        collector = Collectors::State.new(config: config, store: store, s3_client: aws_s3(account))
        result = collector.collect(account)
        say("state #{account.name}: #{result.resources} resources in #{result.state_files} state files")
        result.skipped.each { |s| say("  skipped #{s}", :yellow) }
      end
    end

    def collect_history
      collector = Collectors::History.new(store: store)
      selected_repositories.each do |repository|
        collector.collect(repository).each do |r|
          say("history #{repository.name} #{r.environment} (#{r.branch}): #{r.located} of #{r.addresses} blocks found")
        end
      end
    end

    def discover_progress(account)
      return nil if options[:quiet]

      progress = ->(line) { warn("discover #{account.name}: #{line}") }
      progress.call("profile: #{account.profile || "default credentials (no profile in #{options[:config]})"}")
      progress
    end

    def print_tab(items)
      listed = options[:all] ? %i[uncategorized hidden] : %i[uncategorized]
      if listed.include?(items.first.source)
        items.each { |item| say("  #{item.arn}") }
      elsif items.first.source != :hidden
        items.map { |i| i.service.to_s }.tally.sort.each { |service, n| say("  #{service.ljust(24)} #{n}") }
      end
    end

    def selected_accounts
      options[:account] ? [config.account(options[:account])] : config.accounts
    end

    def selected_repositories
      return config.repositories unless options[:repository]

      [config.repository(options[:repository]) || raise(Error, "unknown repository: #{options[:repository]}")]
    end

    def print_resource(row)
      say("#{row['repository']}  #{row['environment']}  #{row['address']}")
      say("  aws:      #{row['arn'] || row['resource_id']}")
      say("  state:    #{row['state_key']} (#{row['account']} account)")
      say("  created:  #{row['created'] ? commit_line(row['created']) : 'unknown'}")
      say("  modified: #{row['last_modified'] ? commit_line(row['last_modified']) : 'unknown'}")
    end

    def commit_line(commit)
      "#{commit['sha'][0, 8]} #{commit['authored_at'][0, 10]} #{commit['author']}: #{commit['subject']}"
    end

    def config
      @config ||= Config.load(options[:config])
    end

    def catalog
      Catalog.new(store: store, categories: Categories.load(config.categories_path))
    end

    def store
      @store ||= Store.new(config.database)
    end

    def aws_s3(account)
      require "aws-sdk-s3"
      Aws::S3::Client.new(**{ profile: account.profile, region: account.region }.compact)
    end

    def aws_sts(account)
      require "aws-sdk-core"
      Aws::STS::Client.new(**{ profile: account.profile, region: account.region }.compact)
    end

    # ECS clients by region, since clusters can live in any region.
    def aws_ecs(account)
      require "aws-sdk-ecs"
      clients = {}
      ->(region) { clients[region] ||= Aws::ECS::Client.new(**{ profile: account.profile, region: region }.compact) }
    end

    def aws_resource_explorer(account)
      require "aws-sdk-resourceexplorer2"
      Aws::ResourceExplorer2::Client.new(**{ profile: account.profile, region: account.region }.compact)
    end
  end
end
