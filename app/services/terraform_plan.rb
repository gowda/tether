# frozen_string_literal: true

require "open3"

# A refresh-only Terraform plan in a throwaway worktree of a repository
# branch. Returns each resource whose live state differs from state.
class TerraformPlan
  def initialize(repository, branch, env, log:, checkout_path:)
    @repository = repository
    @checkout_path = checkout_path
    @branch = branch
    @env = env.merge("TF_IN_AUTOMATION" => "1", "TF_INPUT" => "0")
    @log = log
  end

  def drift
    Dir.mktmpdir("tether-plan") do |dir|
      ref = local? ? @branch : "origin/#{@branch}"
      git("worktree", "add", "--detach", dir, ref)
      begin
        plan(File.join(dir, @repository.terraform_dir.to_s))
      ensure
        git("worktree", "remove", "--force", dir)
      end
    end
  end

  private

  def local?
    @repository.local_path.present?
  end

  def plan(dir)
    run!(dir, "terraform", "init", "-input=false", "-lock=false")
    output = run!(dir, "terraform", "plan", "-refresh-only", "-lock=false", "-input=false", "-json")
    output.lines.filter_map do |line|
      finding(JSON.parse(line))
    rescue StandardError
      nil
    end
  end

  def finding(message)
    return unless message["type"] == "resource_drift"

    change = message["change"]
    { address: change.dig("resource", "addr"), type: change.dig("resource", "resource_type"),
      drift: [{ "action" => change["action"] }] }
  end

  def git(*)
    run!(@checkout_path, "git", *)
  end

  def run!(dir, *command)
    output, status = Open3.capture2e(@env, *command, chdir: dir)
    @log.call("$ #{command.join(' ')}")
    raise "#{command.first(2).join(' ')} failed: #{output.lines.last(5).join}" unless status.success?

    output
  end
end
