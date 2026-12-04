# frozen_string_literal: true

require "rails_helper"

RSpec.describe CodeMap do
  let(:project) { create_tenant.last }
  let(:repository) do
    project.repositories.create!(name: "shop", local_path: "/tmp/fixture-shop", branches: { "develop" => "main" })
  end
  let(:mapper) { described_class.new(repository) }

  def old_mapping(repository)
    repository.code_mappings.create!(project: project, environment: "retired", branch: "retired",
                                     path: "main.tf", block_address: "aws_s3_bucket.shop",
                                     terraform_type: "aws_s3_bucket",
                                     first_line: 1, last_line: 3, level: "matched")
  end

  it "prunes only its retired environments through the commit guard after reading branches" do
    retired = old_mapping(repository)
    other = project.repositories.create!(name: "other", local_path: "/tmp/fixture-other")
    kept = old_mapping(other)
    allow(mapper).to receive(:files).and_return({})
    allow(mapper).to receive(:head_commit).and_return({})
    visibility = []
    guard = lambda do |&write|
      write.call
      visibility << CodeMapping.exists?(retired.id)
    end

    mapper.refresh(repository.local_path, commit: guard)
    expect(visibility).to eq([true, false])
    expect(CodeMapping.exists?(kept.id)).to be(true)
  end

  it "keeps retired mappings when a branch cannot be read" do
    retired = old_mapping(repository)
    allow(mapper).to receive(:files).and_raise(Tether::Error, "Read failed")
    expect { mapper.refresh(repository.local_path) }.to raise_error(Tether::Error, "Read failed")
    expect(CodeMapping.exists?(retired.id)).to be(true)
  end
end
