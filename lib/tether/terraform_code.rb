# frozen_string_literal: true

module Tether
  # Reads Terraform code without running Terraform: each resource block, where
  # it is, and what its top-level arguments and tags say, as far as the code
  # alone can tell. Locals are resolved, local modules are read once per call
  # with that call's arguments, and what only a plan knows (variables, data
  # sources, other resources) stays a wildcard: "${var.env}-api" still
  # matches "uat-api".
  #
  # - Syntax: brackets and strings in the text of an expression
  # - Source: the blocks of one file, each argument as raw text
  # - Value: what an expression says about a string
  # - Scope and Expression: the value of an expression in one module
  # - Configuration: the modules of a repository, each call expanded
  #
  # It depends on nothing else in Tether: give it files, get blocks.
  module TerraformCode
    Block = Struct.new(:type, :name, :module_path, :path, :first_line, :last_line, :arguments, :tags, :repeated,
                       keyword_init: true) do
      def address = "#{module_path}#{type}.#{name}"
    end

    # files maps a path to the text of each .tf file of a repository.
    def self.blocks(files)
      Configuration.new(files).blocks
    end
  end
end

require_relative "terraform_code/syntax"
require_relative "terraform_code/value"
require_relative "terraform_code/source"
require_relative "terraform_code/scope"
require_relative "terraform_code/expression"
require_relative "terraform_code/configuration"
