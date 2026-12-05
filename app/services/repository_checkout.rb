# frozen_string_literal: true

require "open3"
require "tmpdir"

# A remote checkout belongs to one job on the worker that created it.
class RepositoryCheckout
  def initialize(repository, github: GithubApp.new)
    @repository = repository
    @github = github
  end

  def self.purge_legacy!
    path = Rails.root.join("storage/repos")
    FileUtils.remove_entry_secure(path) if path.exist?
  end

  def open
    return yield @repository.local_path if @repository.local_path.present?

    raise Tether::Error, "#{@repository.name}: GitHub App is not configured" unless GithubApp.configured?

    Dir.mktmpdir("tether-repository-#{@repository.id}-") do |path|
      clone(path)
      yield path
    end
  end

  private

  def clone(path)
    token = @github.installation_token(@repository)
    url = "https://github.com/#{@repository.github}.git"
    auth = { "TETHER_GIT_AUTH" => "Authorization: Basic #{Base64.strict_encode64("x-access-token:#{token}")}" }
    run(auth, "git", "--config-env=http.extraHeader=TETHER_GIT_AUTH", "clone", "--no-checkout", url, path)
    fetch_branches(path, auth)
  end

  # The collectors read branches by name, so each environment branch and
  # the default branch become local branches at the remote's head.
  def fetch_branches(path, auth)
    [*@repository.branches.values, @repository.default_branch].compact_blank.uniq.each do |branch|
      run(auth, "git", "-C", path, "--config-env=http.extraHeader=TETHER_GIT_AUTH", "fetch", "--quiet",
          "--update-head-ok", "origin", "+refs/heads/#{branch}:refs/heads/#{branch}")
    end
  end

  def run(env, *command)
    _output, error, status = Open3.capture3(env, *command)
    return if status.success?

    raise Tether::Error,
          "#{command[0..2].join(' ')} failed: #{error.gsub(/x-access-token:[^@]+@/, '')}"
  end
end
