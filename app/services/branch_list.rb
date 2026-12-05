# frozen_string_literal: true

# Parses "environment = branch" lines, as the repository form takes them.
module BranchList
  module_function

  def parse(text)
    text.to_s.lines.filter_map do |line|
      environment, branch = line.split(/[=:]/, 2).map(&:strip)
      [environment, branch] if environment.present? && branch.present?
    end.to_h
  end

  def format(branches)
    branches.to_h.map { |environment, branch| "#{environment} = #{branch}" }.join("\n")
  end
end
