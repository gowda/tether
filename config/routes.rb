# frozen_string_literal: true

Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # The apex host: find or create a workspace, and Google sign-in.
  constraints(->(req) { TenantHost.apex?(req.host) }) do
    root "apex#show", as: :apex_root
    post "find", to: "apex#find", as: :apex_find
    get "workspaces/new", to: "apex#new_workspace", as: :new_apex_workspace
    get "workspaces/address", to: "apex#workspace_address", as: :apex_workspace_address
    post "workspaces", to: "apex#create_workspace", as: :apex_workspaces
    get "login", to: "apex#login", as: :apex_login
    get "auth/google_oauth2/callback", to: "apex#callback"
    get "auth/failure", to: "apex#failure", as: :apex_failure
    get "github/setup", to: "github#setup", as: :github_setup
  end
  post "github/webhooks", to: "github#webhook", as: :github_webhooks

  # A workspace's subdomain.
  resource :session, only: %i[new destroy] do
    get :claim
    post :dev
  end

  root "overview#show"
  post "scan", to: "scans#create", as: :scan

  resources :accounts do
    member do
      post :check
      post :discover
    end
  end
  resources :runs, only: :show, controller: "sync_runs"
  get "accounts/:id/cloudformation.yml", to: "accounts#cloudformation", as: :cloudformation_account

  resources :repositories, except: :show do
    post :history, on: :member
    post :connect, on: :collection
    resources :state_sources, only: %i[index create destroy]
  end
  resources :code_mappings, only: :update

  get "apps/:slug", to: "applications#show", as: :application_slug
  get "apps/:slug/repository", to: "application_repositories#new", as: :application_repository_form
  post "apps/:slug/repository", to: "application_repositories#create", as: :application_repository
  delete "apps/:slug/repositories/:repository_id",
         to: "application_repositories#destroy", as: :application_repository_link
  get "resources/:slug", to: "details#show", as: :resource

  # Application names are free text, such as owner/name; the address uses
  # a slug of the name.
  direct :application do |name, options|
    route_for(:application_slug, name.to_s.parameterize, options)
  end

  direct :resource_for do |arn, options|
    route_for(:resource, Tether::Slug.for(arn), options)
  end

  get "uncategorized", to: "uncategorized#show", as: :uncategorized
  get "uncategorized/suggestions/:id", to: "uncategorized#suggestion", as: :suggestion
  get "hidden", to: "hidden#show", as: :hidden
  get "search", to: "search#show", as: :search

  resource :categories, only: %i[edit update] do
    post :accept
  end

  get "terraform/new", to: "terraform#new", as: :new_terraform

  get "drift", to: "drift#index", as: :drift
  post "drift/check", to: "drift#check", as: :drift_check
  get "cost", to: "cost#show", as: :cost
  post "cost/refresh", to: "cost#refresh", as: :cost_refresh
  resources :capabilities, only: %i[create update destroy]
  post "health/refresh", to: "health#refresh", as: :health_refresh
end
