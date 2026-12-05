# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_01_000027) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "application_repositories", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "application", null: false
    t.bigint "repository_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "application", "repository_id"], name: "idx_on_project_id_application_repository_id_9387453110", unique: true
    t.index ["project_id"], name: "index_application_repositories_on_project_id"
    t.index ["repository_id"], name: "index_application_repositories_on_repository_id"
  end

  create_table "aws_accounts", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.string "account_id", null: false
    t.string "region", default: "us-east-1", null: false
    t.string "role_arn"
    t.string "external_id", null: false
    t.string "resource_explorer_view_arn"
    t.jsonb "verification", default: {}, null: false
    t.datetime "verified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "account_id"], name: "index_aws_accounts_on_project_id_and_account_id", unique: true
    t.index ["project_id", "name"], name: "index_aws_accounts_on_project_id_and_name", unique: true
    t.index ["project_id", "slug"], name: "index_aws_accounts_on_project_id_and_slug", unique: true
    t.index ["project_id"], name: "index_aws_accounts_on_project_id"
  end

  create_table "capabilities", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "name", null: false
    t.string "categories", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "name"], name: "index_capabilities_on_project_id_and_name", unique: true
    t.index ["project_id"], name: "index_capabilities_on_project_id"
  end

  create_table "code_mappings", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "repository_id", null: false
    t.string "environment", default: "", null: false
    t.string "branch", null: false
    t.string "path", null: false
    t.string "block_address", null: false
    t.string "terraform_type", null: false
    t.integer "first_line", null: false
    t.integer "last_line", null: false
    t.text "code"
    t.string "level", null: false
    t.string "confirmed_by"
    t.string "arns", default: [], null: false, array: true
    t.string "candidates", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "commit", default: {}, null: false
    t.datetime "read_at"
    t.index ["project_id"], name: "index_code_mappings_on_project_id"
    t.index ["repository_id", "environment", "path", "block_address"], name: "index_code_mappings_unique", unique: true
    t.index ["repository_id"], name: "index_code_mappings_on_repository_id"
  end

  create_table "cost_lines", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "account", null: false
    t.date "month", null: false
    t.string "dimension", null: false
    t.string "key", null: false
    t.decimal "amount", precision: 14, scale: 4, null: false
    t.string "unit", default: "USD", null: false
    t.index ["project_id", "account", "month", "dimension", "key"], name: "index_cost_lines_unique", unique: true
    t.index ["project_id"], name: "index_cost_lines_on_project_id"
  end

  create_table "drift_findings", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "repository", null: false
    t.string "environment", null: false
    t.string "address", null: false
    t.string "tf_type", null: false
    t.jsonb "drift", default: [], null: false
    t.datetime "first_seen_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "repository", "environment", "address"], name: "index_drift_findings_unique", unique: true
    t.index ["project_id"], name: "index_drift_findings_on_project_id"
  end

  create_table "github_installations", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "installation_id", null: false
    t.string "account_login", null: false
    t.string "account_type", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "repository_ids", default: [], null: false, array: true
    t.index ["installation_id"], name: "index_github_installations_on_installation_id", unique: true
    t.index ["project_id"], name: "index_github_installations_on_project_id", unique: true
  end

  create_table "health_signals", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "account", null: false
    t.string "arn", null: false
    t.string "kind", null: false
    t.string "severity", default: "warning", null: false
    t.string "message", null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account", "arn"], name: "index_health_signals_on_account_and_arn"
    t.index ["project_id"], name: "index_health_signals_on_project_id"
  end

  create_table "inventory_items", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "account", null: false
    t.string "arn", null: false
    t.string "service"
    t.string "resource_type"
    t.string "region"
    t.jsonb "tags", default: {}, null: false
    t.jsonb "details", default: {}, null: false
    t.index ["project_id", "account", "arn"], name: "index_inventory_items_on_project_id_and_account_and_arn", unique: true
    t.index ["project_id"], name: "index_inventory_items_on_project_id"
  end

  create_table "memberships", force: :cascade do |t|
    t.bigint "workspace_id", null: false
    t.bigint "user_id", null: false
    t.string "role", default: "member", null: false
    t.string "status", default: "active", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_memberships_on_user_id"
    t.index ["workspace_id", "user_id"], name: "index_memberships_on_workspace_id_and_user_id", unique: true
    t.index ["workspace_id"], name: "index_memberships_on_workspace_id"
  end

  create_table "projects", force: :cascade do |t|
    t.bigint "workspace_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "slug"], name: "index_projects_on_workspace_id_and_slug", unique: true
    t.index ["workspace_id"], name: "index_projects_on_workspace_id"
  end

  create_table "repositories", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "name", null: false
    t.string "github"
    t.bigint "github_id"
    t.string "default_branch"
    t.string "local_path"
    t.string "terraform_dir", default: ".", null: false
    t.jsonb "branches", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "github_grant_id"
    t.index ["project_id", "github_id"], name: "index_repositories_on_project_id_and_github_id", unique: true
    t.index ["project_id", "name"], name: "index_repositories_on_project_id_and_name", unique: true
    t.index ["project_id"], name: "index_repositories_on_project_id"
  end

  create_table "resource_blocks", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "repository", null: false
    t.string "environment", null: false
    t.string "block_address", null: false
    t.string "branch", null: false
    t.string "sha", null: false
    t.string "path", null: false
    t.integer "first_line", null: false
    t.integer "last_line", null: false
    t.text "code", null: false
    t.index ["project_id", "repository", "environment", "block_address"], name: "index_resource_blocks_unique", unique: true
    t.index ["project_id"], name: "index_resource_blocks_on_project_id"
  end

  create_table "resource_commits", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "repository", null: false
    t.string "environment", null: false
    t.string "branch", null: false
    t.string "block_address", null: false
    t.string "sha", null: false
    t.string "authored_at", null: false
    t.string "author", null: false
    t.string "subject", null: false
    t.index ["project_id"], name: "index_resource_commits_on_project_id"
    t.index ["repository", "environment", "block_address"], name: "idx_on_repository_environment_block_address_d7c637096e"
  end

  create_table "settings", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "key", null: false
    t.text "value", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "key"], name: "index_settings_on_project_id_and_key", unique: true
    t.index ["project_id"], name: "index_settings_on_project_id"
  end

  create_table "state_resources", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "account", null: false
    t.string "state_key", null: false
    t.string "repository", null: false
    t.string "environment", null: false
    t.string "address", null: false
    t.string "block_address", null: false
    t.string "tf_type", null: false
    t.string "resource_id"
    t.string "arn"
    t.jsonb "tags", default: {}, null: false
    t.string "mode", default: "managed", null: false
    t.jsonb "tf_attributes", default: {}, null: false
    t.index ["account", "state_key"], name: "index_state_resources_on_account_and_state_key"
    t.index ["arn"], name: "index_state_resources_on_arn"
    t.index ["project_id"], name: "index_state_resources_on_project_id"
    t.index ["repository", "environment"], name: "index_state_resources_on_repository_and_environment"
    t.index ["resource_id"], name: "index_state_resources_on_resource_id"
  end

  create_table "state_sources", force: :cascade do |t|
    t.bigint "repository_id", null: false
    t.bigint "aws_account_id", null: false
    t.string "environment", null: false
    t.string "key", null: false
    t.string "bucket"
    t.string "object_key"
    t.integer "resources_count"
    t.datetime "read_at"
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["aws_account_id"], name: "index_state_sources_on_aws_account_id"
    t.index ["repository_id", "environment"], name: "index_state_sources_on_repository_id_and_environment", unique: true
    t.index ["repository_id"], name: "index_state_sources_on_repository_id"
  end

  create_table "sync_runs", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "kind", null: false
    t.string "subject", null: false
    t.string "status", default: "queued", null: false
    t.text "log", default: "", null: false
    t.string "error"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind", "subject", "created_at"], name: "index_sync_runs_on_kind_and_subject_and_created_at"
    t.index ["project_id"], name: "index_sync_runs_on_project_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.string "name"
    t.boolean "platform_admin", default: false, null: false
    t.datetime "last_signed_in_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
  end

  create_table "workspaces", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "sso_domains", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_workspaces_on_slug", unique: true
  end

  add_foreign_key "application_repositories", "projects"
  add_foreign_key "application_repositories", "repositories"
  add_foreign_key "aws_accounts", "projects"
  add_foreign_key "capabilities", "projects"
  add_foreign_key "code_mappings", "projects"
  add_foreign_key "code_mappings", "repositories"
  add_foreign_key "cost_lines", "projects"
  add_foreign_key "drift_findings", "projects"
  add_foreign_key "github_installations", "projects"
  add_foreign_key "health_signals", "projects"
  add_foreign_key "inventory_items", "projects"
  add_foreign_key "memberships", "users"
  add_foreign_key "memberships", "workspaces"
  add_foreign_key "projects", "workspaces"
  add_foreign_key "repositories", "projects"
  add_foreign_key "resource_blocks", "projects"
  add_foreign_key "resource_commits", "projects"
  add_foreign_key "settings", "projects"
  add_foreign_key "state_resources", "projects"
  add_foreign_key "state_sources", "aws_accounts"
  add_foreign_key "state_sources", "repositories"
  add_foreign_key "sync_runs", "projects"
end
