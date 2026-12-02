# frozen_string_literal: true

require "erb"
require "time"

module Tether
  # Writes the read-only view: one self-contained HTML file with a tab per
  # repository, per manual category, Uncategorized and Hidden. Nothing in it
  # changes AWS or the index. It only prepares text, such as import blocks or
  # categories.yml rules, for you to put in a pull request.
  class Report
    include ERB::Util
    include Pieces
    include Cards
    include Tasks
    include Details

    TEMPLATE = File.join(__dir__, "templates", "report.html.erb")

    def initialize(catalog:, config:, store:, generated_at: Time.now.utc)
      @catalog = catalog
      @config = config
      @store = store
      @generated_at = generated_at
      @importer = TerraformImport.new
    end

    def render
      html = ERB.new(File.read(TEMPLATE, encoding: "UTF-8"), trim_mode: "-").result(binding)
      html.sub("/* icons */") { Icons.css(html) }
    end

    def write(path)
      File.write(path, render)
    end

    private

    def tabs
      @catalog.tabs
    end

    # A repository tab shows its resources as a flow. Other tabs list them.
    def flow_tab?(name)
      @state_repositories ||= @catalog.items.select { |item| item.source == :terraform }.map(&:category).uniq
      @config.repository(name) && @state_repositories.include?(name)
    end

    def slug(name)
      "tab-#{name.downcase.gsub(/[^a-z0-9]+/, '-')}"
    end

    def selectable?(item)
      %i[uncategorized manual].include?(item.source)
    end

    def suggestions
      @suggestions ||= @catalog.suggestions
    end

    def suggestions_yaml
      @catalog.suggestions_yaml
    end

    # A state resource that discovery should have listed but did not. Parts of
    # other resources, such as a queue policy, never appear in discovery.
    def missing_from_discovery?(item)
      any_discovery? && !item.discovered && item.state.any? { |r| !Catalog::PART_TYPES.include?(r["type"]) }
    end

    def by_service(items)
      items.group_by(&:service).sort_by { |service, list| [-list.size, service.to_s] }
    end

    def import_block(item)
      return nil unless item.discovered

      @importer.block("arn" => item.arn, "resource_type" => item.resource_type, "tags" => item.tags)&.to_hcl
    end

    def commit_html(repository, commit)
      return %(<span class="muted">not found</span>) unless commit

      sha = commit["sha"][0, 8]
      url = "https://github.com/#{github(repository)}/commit/#{commit['sha']}"
      link = github(repository) ? %(<a href="#{h(url)}">#{sha}</a>) : sha
      %(<span class="commit">#{link} <span class="muted">#{h(commit['authored_at'][0, 10])}</span></span>) +
        %(<span class="subject">#{h(commit['subject'])}</span>)
    end

    # The resource block on the release branch: a link to it on GitHub and
    # its code, with line numbers, folded away until opened.
    def code_html(row, open: false)
      block = row["block"]
      return "" unless block

      where = "#{block['path']}:#{block['first_line']}-#{block['last_line']}"
      repo = github(row["repository"])
      url = repo && "https://github.com/#{repo}/blob/#{block['branch']}/#{block['path']}" \
                    "#L#{block['first_line']}-L#{block['last_line']}"
      link = url ? %( <a class="gh" href="#{h(url)}">open on GitHub</a>) : ""
      summary = "<code>#{h(where)}</code> on #{h(block['branch'])}#{link}"
      %(<details class="code"#{' open' if open}><summary>#{summary}</summary>) +
        %(<div class="code-head">as of #{h(block['sha'][0, 8])}, when history was last collected</div>) +
        %(#{numbered(block)}</details>)
    end

    def numbered(block)
      lines = block["code"].lines.each_with_index.map do |line, i|
        %(<span class="ln">#{block['first_line'] + i}</span>#{h(line.chomp)})
      end
      %(<pre class="tf">#{lines.join("\n")}</pre>)
    end

    # Tags that say what a resource is come first; the rest fold away.
    def tag_split(tags)
      keys = %w[Name app application service managed_by environment]
      sorted = tags.sort_by { |key, _| [keys.index(key) || keys.size, key] }
      [sorted.first(3), sorted.drop(3)]
    end

    def any_discovery?
      @any_discovery ||= @catalog.items.any?(&:discovered) ? :yes : :no
      @any_discovery == :yes
    end

    def github(repository)
      @config.repository(repository)&.github
    end

    def discovery_summary
      accounts = @config.accounts.filter_map do |account|
        at = @store.meta("discovery:#{account.id}")
        at && "#{account.name} at #{at[0, 16].tr('T', ' ')} UTC"
      end
      accounts.empty? ? "No discovery loaded yet: only Terraform state is shown." : "Discovery: #{accounts.join(', ')}."
    end
  end
end
