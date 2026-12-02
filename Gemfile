# frozen_string_literal: true

source "https://rubygems.org"

gem "bootsnap", require: false
gem "cssbundling-rails"
gem "jsbundling-rails"
gem "mission_control-jobs"
gem "pg", "~> 1.1"
gem "propshaft"
gem "puma", ">= 5.0"
gem "rails", "~> 8.1.4"
gem "solid_cable"
gem "solid_queue"
gem "stimulus-rails"
gem "turbo-rails"
gem "tzinfo-data", platforms: %i[windows jruby]

# Sign-in with Google Workspace
gem "omniauth-google-oauth2"
gem "omniauth-rails_csrf_protection"

# AWS, read-only
gem "aws-sdk-cloudfront", "~> 1.0"
gem "aws-sdk-cloudwatch", "~> 1.0"
gem "aws-sdk-costexplorer", "~> 1.0"
gem "aws-sdk-ec2", "~> 1.0"
gem "aws-sdk-ecs", "~> 1.0"
gem "aws-sdk-elasticloadbalancingv2", "~> 1.0"
gem "aws-sdk-iam", "~> 1.0"
gem "aws-sdk-lambda", "~> 1.0"
gem "aws-sdk-rds", "~> 1.0"
gem "aws-sdk-resourceexplorer2", "~> 1.0"
gem "aws-sdk-route53", "~> 1.0"
gem "aws-sdk-s3", "~> 1.0"
gem "aws-sdk-servicediscovery", "~> 1.0"
gem "aws-sdk-sqs", "~> 1.0"

# The command-line tool in bin/tether
gem "sqlite3", "~> 2.0"
gem "thor", "~> 1.3"

group :development, :test do
  gem "brakeman", require: false
  gem "bundler-audit", require: false
  gem "debug", platforms: %i[mri windows], require: "debug/prelude"
  gem "dotenv"
  gem "rspec-rails", "~> 8.0"
  gem "rubocop", require: false
  gem "rubocop-rails", require: false
end

group :development do
  gem "web-console"
end

group :test do
  gem "capybara"
  gem "cuprite"
end
