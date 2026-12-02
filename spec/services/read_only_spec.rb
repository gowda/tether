# frozen_string_literal: true

require "rails_helper"

# Tether never changes AWS. Every call on an AWS client in the app and the
# library must be a read.
READ_OPERATIONS = /\A(describe|list|get|search|assume_role|each_page)/

RSpec.describe "Read-only AWS access" do
  it "calls only read operations on AWS clients" do
    files = Rails.root.glob("{app,lib}/**/*.rb")
    receivers = %w[session\.\w+(?:\([^)]*\))? client @s3 @client cost_explorer cloudwatch \.sqs \.sts resource_explorer]
    pattern = /(?:#{receivers.join('|')})\.(\w+)/
    calls = files.flat_map do |file|
      File.read(file).scan(pattern).flatten.map { |name| [file.relative_path_from(Rails.root).to_s, name] }
    end
    known = %w[call]
    writes = calls.reject { |_, name| name.match?(READ_OPERATIONS) || known.include?(name) }
    expect(calls.size).to be > 8
    expect(writes).to be_empty
  end
end
