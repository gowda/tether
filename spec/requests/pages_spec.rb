# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Pages" do
  let!(:tenant) { create_tenant }
  let(:project) { tenant[2] }
  let!(:account) { load_shop(project) }

  before { sign_in_to(tenant[0], tenant[1]) }

  it "shows a run's log on a page of its own, linked from the accounts table" do
    run = SyncRun.create!(project: project, kind: "discovery", subject: account.slug, status: "succeeded",
                          log: "resource explorer: 12 resources\n")
    get "/accounts"
    expect(response.body)
      .to match(%r{<a target="_blank" rel="noopener" class="new-tab" href="/runs/#{run.id}">View log})
    get "/runs/#{run.id}"
    expect(response.body).to include("Discovery of #{account.name}", "resource explorer: 12 resources")
  end

  it "renders every page over the shop fixtures" do
    item = ProjectContext.new(project).items.find { |i| i.source == :terraform }
    paths = ["/", "/apps/shop", "/apps/shop?tab=events", "/apps/shop?tab=schedules", "/apps/shop?tab=monitoring",
             "/uncategorized", "/hidden", "/search?q=shop", "/categories/edit", "/accounts", "/accounts/#{account.id}",
             "/accounts/#{account.id}?setup=cloudformation", "/accounts/#{account.id}?setup=manual",
             "/accounts/new", "/repositories", "/repositories/new", "/drift", "/cost",
             "/resources/#{Tether::Slug.for(item.arn)}", "/repositories/#{project.repositories.first.id}/state_sources"]
    paths.each do |path|
      get path
      expect(response).to have_http_status(:ok), "#{path} answered #{response.status}"
    end
  end

  it "counts what the catalog finds" do
    get "/"
    summary = ProjectSummary.new(ProjectContext.new(project), environment: "develop")
    expect(response.body).to include(summary.tracked.to_s)
    expect(summary.tracked).to be_positive
  end

  it "generates import blocks for discovered resources" do
    item = ProjectContext.new(project).items.find { |i| i.discovered && Tether::TerraformImport.supported?(i.resource_type) }
    get new_terraform_path(arns: [item.arn])
    expect(response.body).to include("import {")
  end

  it "shows the -dev brand outside production" do
    get "/"
    expect(response.body).to include(%(href="/dev/favicon.ico"), "tether-lockup-dev")
  end

  it "saves the role on the account page in place, then offers the access check" do
    account.update!(role_arn: nil)
    target = ActionView::RecordIdentifier.dom_id(account, :access_step)
    role_arn = "arn:aws:iam::111111111111:role/TetherReadOnly"
    patch account_path(account), params: { section: "access_step", aws_account: { role_arn: role_arn } },
                                 headers: turbo
    expect(response.body).to include(%(target="#{target}"), "Check access")
    expect(account.reload.role_arn).to eq(role_arn)

    patch account_path(account), params: { section: "access_step", aws_account: { role_arn: "TetherReadOnly" } },
                                 headers: turbo
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(%(target="#{target}"), "field-error")
  end

  it "summarizes discovery on the account page, and keeps the log for development" do
    project.sync_runs.create!(kind: "discovery", subject: account.slug, status: "succeeded",
                              log: "page 1: 3 resources\n", finished_at: Time.current)
    get account_path(account)
    expect(response.body).to include("Most used", "AWS service")
    expect(response.body).not_to include("page 1: 3 resources")
  end

  it "queues a scan" do
    expect { post scan_path }.to have_enqueued_job(ScanJob).with(project, kind_of(Array))
  end

  it "starts a scan in place: every run shows queued and the scan buttons show Scanning" do
    expect { post scan_path, headers: turbo }.to have_enqueued_job(ScanJob).with(project, kind_of(Array))
    expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
    expect(SyncRun.latest(project, "discovery", account.slug).status).to eq("queued")
    expect(response.body).to include(%(target="scan_all"),
                                     %(target="#{SyncRun.latest(project, 'discovery', account.slug).dom_id}"))
    expect(response.body).to match(/<button[^>]*disabled[^>]*>Scanning <span class="spinner"/)
    expect { post scan_path, headers: turbo }.not_to have_enqueued_job(ScanJob)
  end

  it "starts only unclaimed scan runs and replaces abandoned runs" do
    active = project.sync_runs.create!(kind: "discovery", subject: account.slug)
    stale = project.sync_runs.create!(kind: "history", subject: "shop", status: "running",
                                      updated_at: TrackedJob::COLLECTION_LIMIT.ago - 1.minute)

    post scan_path
    ids = %w[state history].map { |kind| SyncRun.latest(project, kind, "shop").id }
    expect(ScanJob).to have_been_enqueued.with(project, ids)
    expect(project.sync_runs.where(kind: "discovery").pluck(:id)).to eq([active.id])
    expect(SyncRun.latest(project, "history", "shop").id).not_to eq(stale.id)
  end

  it "discovers one account from its row in the accounts table" do
    get "/accounts"
    expect(response.body).to include(%(id="#{ActionView::RecordIdentifier.dom_id(account, 'discovery_row')}"))
    post discover_account_path(account), headers: turbo
    expect(response.body).to include(%(target="#{ActionView::RecordIdentifier.dom_id(account, 'discovery_row')}"))
  end

  def flow_file
    Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/flow.tfstate"), "application/json")
  end

  def turbo
    { "Accept" => Mime[:turbo_stream].to_s }
  end

  context "with a repository's Terraform state" do
    let(:repository) { project.repositories.create!(name: "Acme/Flow", local_path: "/tmp/flow") }

    it "uploads the state of an environment and reads it" do
      expect do
        post repository_state_sources_path(repository),
             params: { state_source: { file: flow_file, environment: "uat" } }, headers: turbo
      end.to have_enqueued_job(StateSyncJob).with(repository)
      source = repository.state_sources.find_by!(environment: "uat")
      expect(source.content).to be_nil
      indexed = StateResource.where(project: project, repository: repository.name, environment: "uat")
      expect(indexed).not_to be_empty
      expect(indexed.pluck(:tf_attributes).to_json).not_to include("fixture-state-secret")
      config = ProjectContext.new(project).config
      expect(config.repository_for_state_key(source.key)).to eq("Acme/Flow")
      expect(config.environment_for_state_key(source.key, config.account(account.slug))).to eq("uat")
    end

    it "replaces the earlier state of the same environment" do
      2.times do
        post repository_state_sources_path(repository),
             params: { state_source: { file: flow_file, environment: "uat" } }, headers: turbo
      end
      expect(repository.state_sources.count).to eq(1)
    end

    it "suggests existing environments, accepts a new one, and switches environments on the current page" do
      post repository_state_sources_path(repository),
           params: { state_source: { file: flow_file, environment: "uat" } }, headers: turbo
      get repository_state_sources_path(repository)
      input = response.parsed_body.at_css('input[name="state_source[environment]"][list]')
      expect(input).to be_present
      expect(response.parsed_body.at_css("datalist##{input['list']} option[value=uat]")).to be_present

      post repository_state_sources_path(repository),
           params: { state_source: { file: flow_file, environment: "production" } }, headers: turbo
      expect(repository.state_sources.pluck(:environment)).to contain_exactly("uat", "production")

      get application_path(repository.name, tab: "events", env: "uat")
      selector = response.parsed_body.at_css("#environment-selector")
      expect(selector["action"]).to eq(application_path(repository.name))
      expect(selector.at_css('input[name="tab"]')["value"]).to eq("events")
      expect(selector.at_css("option[selected]")["value"]).to eq("uat")

      get selector["action"], params: { tab: "events", env: "production" }
      expect(response.parsed_body.at_css("#environment-selector option[selected]")["value"]).to eq("production")
    end

    it "offers the environment of a state source that has not been read" do
      repository.state_sources.create!(aws_account: account, environment: "waiting",
                                       bucket: "fixture-state", object_key: "fixture.tfstate")
      get repository_state_sources_path(repository), params: { env: "waiting" }
      expect(response.parsed_body.at_css("#environment-selector option[selected]")["value"]).to eq("waiting")
    end

    it "keeps an S3 location to read through the account's role" do
      post repository_state_sources_path(repository),
           params: { state_source: { environment: "uat", bucket: "acme-state", object_key: "/uat/flow.tfstate" } },
           headers: turbo
      expect(repository.state_sources.sole).to have_attributes(key: "s3://acme-state/uat/flow.tfstate", content: nil)
    end

    it "addresses an application by a slug of its name" do
      post repository_state_sources_path(repository),
           params: { state_source: { file: flow_file, environment: "develop" } }, headers: turbo
      StateSyncJob.perform_now(repository, map_code: false)
      expect(repository.state_sources.sole.resources_count).to be_positive
      get "/apps/acme-flow"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Acme/Flow")
    end

    it "answers a failed state with each message under its field, in place" do
      post repository_state_sources_path(repository),
           params: { state_source: { environment: "uat", object_key: "x.tfstate" } }, headers: turbo
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('method="morph"', "state_repository_#{repository.id}")
      expect(response.body).to include("S3 bucket is missing")
      expect(flash).to be_empty
    end

    it "asks for a file or an S3 location" do
      post repository_state_sources_path(repository), params: { state_source: { environment: "uat" } }, headers: turbo
      expect(response.body).to include("State file is missing. Choose a .tfstate file")
    end

    it "removes a state and what was read from it" do
      post repository_state_sources_path(repository),
           params: { state_source: { file: flow_file, environment: "develop" } }, headers: turbo
      StateSyncJob.perform_now(repository, map_code: false)
      source = repository.state_sources.sole
      expect do
        delete repository_state_source_path(repository, source), headers: turbo
      end.to have_enqueued_job(CodeHistoryJob).with(repository)
      expect(StateResource.where(project: project, state_key: source.key)).to be_empty
    end
  end

  it "saves an account in place, without leaving the form" do
    patch account_path(account), params: { aws_account: { name: "Develop EU" } }, headers: turbo
    expect(response.body).to include('method="morph"', "form_aws_account_#{account.id}", "Saved")
    expect(account.reload.name).to eq("Develop EU")
    expect(flash).to be_empty
  end

  it "answers a failed save with the message under its field, in place" do
    patch account_path(account), params: { aws_account: { account_id: "12" } }, headers: turbo
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("must be the 12 digits of the AWS account ID")
  end

  it "puts a copy button on the role setup code" do
    allow(RoleSetup).to receive(:trusted_principal).and_return("arn:aws:iam::222222222222:role/fixture-tether")
    get account_path(account)
    expect(response.body).to include(%(data-controller="copy"))
    expect(response.body).to include(%(data-action="copy#copy"))
  end

  it "downloads a template with the account's values and no parameters" do
    allow(RoleSetup).to receive(:trusted_principal).and_return("arn:aws:iam::222222222222:role/fixture-tether")
    get cloudformation_account_path(account)
    template = response.body
    expect(template).not_to include("Parameters:")
    expect(template).not_to include("!Ref")
    expect(template).to include(%(sts:ExternalId: "#{account.external_id}"))
    expect(template).to include("AWS: \"#{RoleSetup.new(account).trusted_principal}\"")
  end

  it "hides role setup artifacts and redirects template downloads without a trusted principal" do
    allow(RoleSetup).to receive(:trusted_principal).and_return(nil)
    %w[terraform cloudformation manual].each do |setup|
      get account_path(account, setup: setup)
      expect(response.body).to include("Set TETHER_TRUSTED_PRINCIPAL")
      expect(response.body).not_to include("Download template", "quick-create", "assume_role_policy", "sts:AssumeRole")
    end

    get cloudformation_account_path(account)
    expect(response).to redirect_to(account_path(account))
    expect(flash[:alert]).to eq(RoleSetup::MISSING_PRINCIPAL)
  end

  {
    "access" => [:check_account_path, AccessCheckJob, "Checking access"],
    "discovery" => [:discover_account_path, DiscoveryJob, "Discovering"]
  }.each do |kind, (route, job, busy)|
    it "starts #{kind} in place, with the button disabled until it ends" do
      expect do
        post public_send(route, account), headers: { "Accept" => Mime[:turbo_stream].to_s }
      end.to have_enqueued_job(job).with(account)
      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include(%(target="#{ActionView::RecordIdentifier.dom_id(account, kind)}"))
      expect(response.body).to match(/<button[^>]*disabled[^>]*>#{busy} <span class="spinner"/)
      expect(flash).to be_empty
      expect(SyncRun.latest(project, kind, account.slug).status).to eq("queued")
    end
  end

  it "keeps the last access results on screen, faded, while a new check runs" do
    account.update!(verification: { "ok" => true,
                                    "probes" => [{ "feature" => "Role", "action" => "sts:AssumeRole", "ok" => true }] })
    project.sync_runs.create!(kind: "access", subject: account.slug, status: "succeeded", log: "ok  Role\n",
                              finished_at: Time.current)
    post check_account_path(account), headers: { "Accept" => Mime[:turbo_stream].to_s }
    expect(response.body).to include('method="morph"')
    expect(response.body).to include("job-results stack-tight is-busy")
    expect(response.body).to include('<span class="badge busy">Ok<span class="spinner"')
    expect(response.body).not_to include("<details open")
  end

  it "uses the queued run when the job starts" do
    post check_account_path(account), headers: { "Accept" => Mime[:turbo_stream].to_s }
    failed = AccessCheck::Probe.new(feature: "Role", action: "sts:AssumeRole", ok: false, message: "denied")
    allow(AccessCheck).to receive(:new).and_return(instance_double(AccessCheck, run: [failed]))
    expect { perform_enqueued_jobs(only: AccessCheckJob) }.not_to(change { project.sync_runs.count })
    expect(SyncRun.latest(project, "access", account.slug).status).to eq("succeeded")
  end

  it "checks access and nothing more: discovery waits for its own button" do
    allow(AccessCheck).to receive(:new).and_return(instance_double(AccessCheck, run: []))
    expect { AccessCheckJob.perform_now(account) }.not_to have_enqueued_job(DiscoveryJob)
    expect(SyncRun.latest(project, "discovery", account.slug)).to be_nil
  end

  it "keeps drift unavailable without starting Terraform" do
    expect(TerraformPlan).not_to receive(:new)
    expect { post drift_check_path }.not_to have_enqueued_job(DriftJob)
    follow_redirect!
    expect(response.body).to include("Drift detection isn't available yet.")

    DriftJob.perform_now(project.repositories.first, "develop")
  end

  it "rejects category rules that do not parse" do
    patch categories_path, params: { categories: { yaml: "categories: [" } }
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "keeps the saved category rules when an accepted rule has the wrong type" do
    original = project.setting(ProjectContext::CATEGORIES_KEY)
    post accept_categories_path, params: { category: "Fixture", arns: [{ wrong: "arn:aws:s3:::fixture" }] }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Fixture", "must use a string for arn")
    expect(project.setting(ProjectContext::CATEGORIES_KEY)).to eq(original)
  end

  it "accepts all suggested applications into the project's rules" do
    post accept_categories_path, params: { all: true }
    expect(project.setting(ProjectContext::CATEGORIES_KEY)).to include("categories")
  end

  it "shows every resource of a suggested application" do
    suggestion = ApplicationSuggestions.new(ProjectContext.new(project)).list.first
    get suggestion_path(suggestion.id)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(*suggestion.items.map { |item| ERB::Util.html_escape(item.name) })
  end

  it "accepts one suggested application under the name the workspace chose" do
    suggestion = ApplicationSuggestions.new(ProjectContext.new(project)).list.first
    post accept_categories_path, params: { suggestion: suggestion.id, category: "Payments" }
    expect(YAML.safe_load(project.setting(ProjectContext::CATEGORIES_KEY))["categories"]).to have_key("Payments")
    expect(response).to redirect_to(uncategorized_path)
  end

  it "opens the new application after accepting a suggestion from its page" do
    suggestion = ApplicationSuggestions.new(ProjectContext.new(project)).list.first
    get suggestion_path(suggestion.id)
    expect(response).to have_http_status(:ok)

    post accept_categories_path, params: { suggestion: suggestion.id, category: "Payments API", from: "suggestion" }

    expect(response).to redirect_to(application_slug_path("payments-api"))
    follow_redirect!
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Payments API")
  end
  it "rejects empty application URLs and collisions while allowing an identical name" do
    rules = [{ "arn" => "arn:aws:s3:::fixture" }]
    yaml = ->(name) { { categories: { yaml: { "categories" => { name => rules } }.to_yaml } } }
    patch categories_path, params: yaml.call("shop")
    expect(response).to have_http_status(:redirect)

    patch categories_path, params: yaml.call("Shop")
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("has the same URL")

    post accept_categories_path, params: { category: "...", arns: ["arn:aws:s3:::fixture"] }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("must contain letters or numbers")
    expect(ProjectContext.new(project.reload).category_names).to eq(["shop"])
  end

  it "switches environments to the form page after an invalid save" do
    repository = project.repositories.find_by!(name: "shop")
    repository.update!(branches: { "develop" => "main", "production" => "main" })
    patch categories_path, params: { categories: { yaml: "[" } }
    expect(response.parsed_body.at_css("#environment-selector")["action"]).to eq(edit_categories_path)

    post accept_categories_path, params: { category: "...", arns: ["arn:aws:s3:::fixture"] }
    expect(response.parsed_body.at_css("#environment-selector")["action"]).to eq(edit_categories_path)

    post accounts_path, params: { aws_account: { account_id: "42" } }
    expect(response.parsed_body.at_css("#environment-selector")["action"]).to eq(new_account_path)

    post repositories_path, params: { repository: { name: "" } }
    expect(response.parsed_body.at_css("#environment-selector")["action"]).to eq(new_repository_path)

    patch repository_path(repository), params: { repository: { name: "" } }
    expect(response.parsed_body.at_css("#environment-selector")["action"]).to eq(edit_repository_path(repository))
  end

  it "preserves a category accepted before the request obtains the project lock" do
    saved = { "categories" => { "First" => [{ "arn" => "arn:aws:s3:::first" }] } }
    allow(SourceLock).to receive(:synchronize).with(project.id).and_wrap_original do |original, id, &block|
      original.call(id) do
        project.set_setting(ProjectContext::CATEGORIES_KEY, saved.to_yaml)
        block.call
      end
    end

    post accept_categories_path, params: { category: "Second", arns: ["arn:aws:s3:::second"] }
    expect(response).to have_http_status(:redirect)
    expect(ProjectContext.new(project).category_names).to eq(%w[First Second])
  end

  it "routes identical short state IDs to distinct resources" do
    row = { repository: "shop", type: "aws_s3_bucket_policy", resource_id: "fixture-only",
            address: "aws_s3_bucket_policy.fixture" }
    store = IndexStore.new(project)
    store.replace_state(account.slug, "first.tfstate", [row.merge(environment: "develop")])
    store.replace_state(account.slug, "second.tfstate", [row.merge(environment: "production")])
    items = ProjectContext.new(project).items.select { |item| item.arn == "fixture-only" }
    expect(items.map(&:key).uniq.size).to eq(2)
    items.each do |item|
      get resource_for_path(item.key)
      expect(response).to have_http_status(:ok)
    end
    expect(ProjectContext.new(project).find_item_by_slug(Tether::Slug.for("fixture-only"))).to be_nil
  end
end
