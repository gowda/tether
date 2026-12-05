# frozen_string_literal: true

source "https://rubygems.org"

gem "bootsnap", "~> 1.26", require: false
gem "cssbundling-rails", "~> 1.4"
gem "jsbundling-rails", "~> 1.3"
gem "pg", "~> 1.7"
gem "propshaft", "~> 1.3"
gem "puma", "~> 8.1"
gem "rails", "~> 8.1"
gem "solid_cable", "~> 4.1"
gem "solid_queue", "~> 1.7"
gem "stimulus-rails", "~> 1.3"
gem "turbo-rails", "~> 2.0"
gem "tzinfo-data", "~> 1.0", platforms: %i[windows jruby]

# Sign-in with Google Workspace
gem "omniauth-google-oauth2", "~> 1.2"
gem "omniauth-rails_csrf_protection", "~> 2.0"

# AWS, read-only
gem "aws-sdk-cloudfront", "~> 1.172"
gem "aws-sdk-cloudwatch", "~> 1.163"
gem "aws-sdk-costexplorer", "~> 1.171"
gem "aws-sdk-ec2", "~> 1.676"
gem "aws-sdk-ecs", "~> 1.261"
gem "aws-sdk-elasticloadbalancingv2", "~> 1.172"
gem "aws-sdk-iam", "~> 1.169"
gem "aws-sdk-lambda", "~> 1.216"
gem "aws-sdk-rds", "~> 1.338"
gem "aws-sdk-resourceexplorer2", "~> 1.68"
gem "aws-sdk-route53", "~> 1.154"
gem "aws-sdk-s3", "~> 1.246"
gem "aws-sdk-servicediscovery", "~> 1.118"
gem "aws-sdk-sqs", "~> 1.131"

# The command-line tool in bin/tether
gem "sqlite3", "~> 2.10"
gem "thor", "~> 1.5"

group :development, :test do
  gem "brakeman", "~> 8.1", require: false
  gem "bundler-audit", "~> 0.9", require: false
  gem "debug", "~> 1.11", platforms: %i[mri windows], require: "debug/prelude"
  gem "dotenv", "~> 3.2"
  gem "rspec-rails", "~> 8.1"
  gem "rubocop", "~> 1.93", require: false
  gem "rubocop-rails", "~> 2.38", require: false
end

group :development do
  gem "web-console", "~> 4.3"
end

group :test do
  gem "capybara", "~> 3.40"
  gem "cuprite", "~> 0.22"
end
