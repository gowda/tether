# frozen_string_literal: true

namespace :tether do
  desc "Create a workspace, its SSO domains, a project and its owner from TETHER_* variables"
  task bootstrap: :environment do
    workspace = Workspace.find_or_initialize_by(slug: ENV.fetch("TETHER_WORKSPACE_SLUG"))
    workspace.update!(name: ENV.fetch("TETHER_WORKSPACE_NAME", workspace.slug.titleize),
                      sso_domains: ENV.fetch("TETHER_SSO_DOMAINS").split(","))
    owner = User.find_or_create_by!(email: ENV.fetch("TETHER_OWNER_EMAIL").strip.downcase)
    workspace.memberships.find_or_create_by!(user: owner) { |membership| membership.role = "owner" }
    workspace.projects.find_or_create_by!(name: ENV.fetch("TETHER_PROJECT_NAME", "Default"))
    puts "#{workspace.name}: #{workspace.url} (owner #{owner.email})"
  end
end

namespace :tether do
  desc "Copy a command-line index (tether.db) into a project: WORKSPACE=slug PROJECT=name FILE=path"
  task import_index: :environment do
    workspace = Workspace.find_by!(slug: ENV.fetch("WORKSPACE"))
    project = workspace.projects.find_by!(name: ENV.fetch("PROJECT", "Default"))
    puts CliIndexImport.new(project, ENV.fetch("FILE")).run.map { |kind, n| "#{n} #{kind}" }.join(", ")
  end
end
