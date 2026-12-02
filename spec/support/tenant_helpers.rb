# frozen_string_literal: true

# A workspace with an owner, a project and one account, and a way to sign
# in to its subdomain.
module TenantHelpers
  def create_tenant(slug: "acme")
    workspace = Workspace.create!(name: slug.titleize, slug: slug, sso_domains: ["#{slug}.example"])
    owner = User.create!(email: "owner@#{slug}.example")
    workspace.memberships.create!(user: owner, role: "owner")
    project = workspace.projects.create!(name: "Default")
    [workspace, owner, project]
  end

  def sign_in_to(workspace, user)
    host! "#{workspace.slug}.localhost"
    get claim_session_path(token: SignIn.token_for(user, workspace))
  end

  # Loads the shop fixtures: a state file, a discovery and a category rule.
  def load_shop(project)
    account = project.aws_accounts.create!(name: "develop", account_id: "111111111111")
    repository = project.repositories.create!(name: "shop", github: "acme/shop", terraform_dir: "infra",
                                              branches: { "develop" => "develop" })
    project.set_setting(ProjectContext::CATEGORIES_KEY, Rails.root.join("spec/fixtures/categories.yml").read)
    load_shop_state(project, account, repository)
    discovery = Tether::Discovery.read(Rails.root.join("spec/fixtures/discovery.json").to_s)
    IndexStore.new(project).replace_inventory("develop", discovery.resources.map { |r| r.transform_keys(&:to_sym) })
    account
  end

  def load_shop_state(project, account, repository)
    source = repository.state_sources.create!(key: "shop.tfstate", environment: "develop", aws_account: account,
                                              content: Rails.root.join("spec/fixtures/shop.tfstate").read)
    project_context = ProjectContext.new(project)
    Tether::Collectors::State.new(config: project_context.config, store: project_context.store, s3_client: nil)
                             .load(project_context.config.account("develop"), source.key, source.content)
  end
end
