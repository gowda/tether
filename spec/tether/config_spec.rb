# frozen_string_literal: true

RSpec.describe Tether::Config do
  subject(:config) { described_class.new(config_data("state_keys" => { "iam/ci.tfstate" => "iam-config" })) }

  let(:develop) { config.account("develop") }

  it "takes the repository from the state file name" do
    expect(config.repository_for_state_key("uat/shop.tfstate")).to eq("shop")
  end

  it "lets state_keys override the repository" do
    expect(config.repository_for_state_key("iam/ci.tfstate")).to eq("iam-config")
  end

  it "takes the environment from a leading branch directory" do
    expect(config.environment_for_state_key("uat/shop.tfstate", develop)).to eq("uat")
  end

  it "falls back to the environment of the account" do
    expect(config.environment_for_state_key("shop.tfstate", develop)).to eq("develop")
    expect(config.environment_for_state_key("iam/ci.tfstate", develop)).to eq("develop")
  end

  it "lets the account's state_environments name the environment of a key" do
    config = described_class.new(config_data.tap do |data|
      data["accounts"]["develop"]["state_environments"] = { "shop.tfstate" => "uat" }
    end)
    expect(config.environment_for_state_key("shop.tfstate", config.account("develop"))).to eq("uat")
  end

  it "gives no environment when the account has none and the key names none" do
    config = described_class.new(config_data.tap { |data| data["accounts"]["develop"]["environment"] = nil })
    expect(config.environment_for_state_key("shop.tfstate", config.account("develop"))).to be_nil
  end

  it "rejects an unknown account" do
    expect { config.account("staging") }.to raise_error(Tether::Error, /unknown account/)
  end
end
