# frozen_string_literal: true

namespace :tether do
  desc "Create a customer, its SSO domains, a project and its owner from TETHER_* variables"
  task bootstrap: :environment do
    customer = Customer.find_or_initialize_by(slug: ENV.fetch("TETHER_CUSTOMER_SLUG"))
    customer.update!(name: ENV.fetch("TETHER_CUSTOMER_NAME", customer.slug.titleize),
                     sso_domains: ENV.fetch("TETHER_SSO_DOMAINS").split(","))
    owner = User.find_or_create_by!(email: ENV.fetch("TETHER_OWNER_EMAIL").strip.downcase)
    customer.memberships.find_or_create_by!(user: owner) { |membership| membership.role = "owner" }
    customer.projects.find_or_create_by!(name: ENV.fetch("TETHER_PROJECT_NAME", "Default"))
    puts "#{customer.name}: #{customer.url} (owner #{owner.email})"
  end
end

namespace :tether do
  desc "Copy a command-line index (tether.db) into a project: CUSTOMER=slug PROJECT=name FILE=path"
  task import_index: :environment do
    customer = Customer.find_by!(slug: ENV.fetch("CUSTOMER"))
    project = customer.projects.find_by!(name: ENV.fetch("PROJECT", "Default"))
    puts CliIndexImport.new(project, ENV.fetch("FILE")).run.map { |kind, n| "#{n} #{kind}" }.join(", ")
  end
end
