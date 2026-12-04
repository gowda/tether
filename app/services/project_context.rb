# frozen_string_literal: true

# Everything Tether knows, assembled for one request or one job: the
# configuration of the library, the index and the catalog.
class ProjectContext
  CATEGORIES_KEY = "categories_yml"

  attr_reader :project

  def initialize(project)
    @project = project
  end

  def categories_yaml
    project.setting(CATEGORIES_KEY) || "categories: {}\n"
  end

  def config
    @config ||= Tether::Config.new(config_data, base_dir: Rails.root.to_s)
  end

  def store
    @store ||= IndexStore.new(project)
  end

  def categories
    @categories ||= Tether::Categories.new(YAML.safe_load(categories_yaml) || {})
  end

  def catalog
    @catalog ||= Tether::Catalog.new(store: store, categories: categories, code: code_owners, relations: relations,
                                     applications: linked_applications)
  end

  def relations
    @relations ||= Tether::Relations.new(store.inventory)
  end

  def tabs
    @tabs ||= catalog.tabs
  end

  delegate :items, to: :catalog

  # Applications that come from code: repositories not linked to an
  # application, and the applications code places resources under, less the
  # ones that are already categories.
  def repository_names
    @repository_names ||= ((project.repositories.order(:name).pluck(:name) - linked_applications.keys) +
                           items.select { |i| %i[terraform code].include?(i.source) }.map(&:category)).uniq -
                          category_names
  end

  # The application a repository's resources are listed under.
  def application_for(repository)
    linked_applications.fetch(repository.name, repository.name)
  end

  # A repository's name mapped to the application it is linked to.
  def linked_applications
    @linked_applications ||= project.application_repositories.joins(:repository)
                                    .pluck("repositories.name", :application).to_h
  end

  # The application or repository tab whose name makes this slug.
  def application_named(slug)
    (repository_names + category_names).find { |name| name.parameterize == slug }
  end

  # The repository linked to an application, or the one it is named after.
  def repository_for(application)
    project.application_repositories.find_by(application: application)&.repository ||
      project.repositories.find_by(name: application)
  end

  def items_in(category)
    tabs.fetch(category, [])
  end

  def uncategorized
    items_in(Tether::Catalog::UNCATEGORIZED)
  end

  def hidden
    items_in(Tether::Catalog::HIDDEN)
  end

  def category_names
    categories.names
  end

  def find_item(arn)
    items_by_arn[arn]
  end

  def find_item_by_slug(slug)
    @items_by_slug ||= items.index_by { |item| Tether::Slug.for(item.arn) }
    @items_by_slug[slug]
  end

  def item?(arn)
    arn.present? && items_by_arn.key?(arn)
  end

  def items_by_arn
    @items_by_arn ||= items.index_by(&:arn)
  end

  # The topology of one repository and environment, with the running tasks
  # from the last discovery.
  def topology(repository, environment)
    rows = store.state_rows(include_data: true).select do |r|
      r["repository"] == repository && r["environment"] == environment
    end
    Tether::Topology.new(rows, owners: owners_index, tasks: tasks, discovered_accounts: discovered_accounts)
  end

  def discovered_accounts
    @discovered_accounts ||= project.aws_accounts.flat_map do |account|
      store.meta("discovery:#{account.account_id}") ? [account.slug, account.account_id] : []
    end
  end

  def tasks
    @tasks ||= store.inventory.select { |r| r["resource_type"] == "ecs:task" }
  end

  def owners_index
    @owners_index ||= store.state_identifiers.each_with_object({}) do |row, index|
      index[row["arn"]] = row["repository"] if row["arn"]
      index[row["resource_id"]] = row["repository"] if row["resource_id"]
    end
  end

  # The repository whose code describes each mapped ARN.
  def code_owners
    @code_owners ||= CodeMapping.mapped.where(project: project).joins(:repository)
                                .pluck(:arns, "repositories.name")
                                .each_with_object({}) do |(arns, name), owners|
      arns.each do |arn|
        owners[arn] ||= name
      end
    end
  end

  def describe_item(item)
    Tether::Describer.new.describe(resource_type: item.resource_type, arn: item.arn, details: item.details,
                                   tags: item.tags)
  end

  # How a resource relates to others, as { "Label" => [[name, arn], ...] }:
  # what it owns and uses, what uses it and where its traffic comes from.
  # Links its description already shows are left out.
  def relation_lines(item, described = describe_item(item))
    shown = described.related.values.flatten(1).map(&:last)
    lines = relation_arns(item.arn, shown).reject { |_, arns| arns.empty? }
    lines.transform_values { |arns| arns.map { |arn, note| related_link(arn, note) } }
  end

  def relation_arns(arn, shown)
    {
      "Part of" => [relations.owner_of(arn)].compact,
      "Owns" => relations.owned(arn).reject { |owned| hidden?(owned) } - shown,
      "Uses" => relations.uses(arn) - shown,
      "Used by" => relations.used_by(arn),
      "Reached from" => relations.traffic_in(arn).map { |c| [c.from, c.note] },
      "Sends to" => relations.traffic_out(arn).map { |c| [c.to, c.note] }
    }
  end

  def related_link(arn, note = nil)
    related = find_item(arn)
    name = related ? describe_item(related).title : Tether::Catalog.short_name(arn)
    [note ? "#{name} (#{note})" : name, arn]
  end

  def hidden?(arn)
    find_item(arn)&.source == :hidden
  end

  private

  def state_sources
    @state_sources ||= StateSource.joins(:repository).where(repositories: { project_id: project.id })
                                  .includes(:repository).to_a
  end

  def config_data
    {
      "accounts" => project.aws_accounts.to_h { |account| [account.slug, account_config(account)] },
      "repositories" => project.repositories.to_h { |repository| [repository.name, repository_config(repository)] },
      "state_keys" => state_sources.to_h { |s| [s.key, s.repository.name] }
    }
  end

  def account_config(account)
    environments = state_sources.select { |s| s.aws_account_id == account.id }.to_h { |s| [s.key, s.environment] }
    { "id" => account.account_id, "region" => account.region,
      "resource_explorer_view" => account.resource_explorer_view_arn, "environment" => nil,
      "state_environments" => environments }
  end

  def repository_config(repository)
    { "path" => repository.checkout_path, "terraform_dir" => repository.terraform_dir,
      "branches" => repository.branches, "github" => repository.github }
  end
end
