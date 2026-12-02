# frozen_string_literal: true

require "open3"

# Keeps a clone of a repository with every environment branch, for the
# history collector and terraform. A local path is used as it is.
class RepositoryCheckout
  def initialize(repository, github: GithubApp.new)
    @repository = repository
    @github = github
  end

  def prepare
    return @repository.local_path if @repository.local_path.present?

    raise Tether::Error, "#{@repository.name}: GitHub App is not configured" unless GithubApp.configured?

    path = @repository.checkout_path
    token = @github.installation_token(@repository)
    url = "https://github.com/#{@repository.github}.git"
    auth = { "TETHER_GIT_AUTH" => "Authorization: Basic #{Base64.strict_encode64("x-access-token:#{token}")}" }
    if File.directory?(File.join(path, ".git"))
      git(path, "remote", "set-url", "origin", url)
    else
      FileUtils.mkdir_p(File.dirname(path))
      run(auth, "git", "--config-env=http.extraHeader=TETHER_GIT_AUTH", "clone", "--no-checkout", url, path)
    end
    fetch_branches(path, auth)
    path
  end

  private

  # The collectors read branches by name, so each environment branch and
  # the default branch become local branches at the remote's head.
  def fetch_branches(path, auth)
    [*@repository.branches.values, @repository.default_branch].compact_blank.uniq.each do |branch|
      run(auth, "git", "-C", path, "--config-env=http.extraHeader=TETHER_GIT_AUTH", "fetch", "--quiet",
          "--update-head-ok", "origin", "+refs/heads/#{branch}:refs/heads/#{branch}")
    end
  end

  def git(path, *)
    run({}, "git", "-C", path, *)
  end

  def run(env, *command)
    _output, error, status = Open3.capture3(env, *command)
    return if status.success?

    raise Tether::Error,
          "#{command[0..2].join(' ')} failed: #{error.gsub(/x-access-token:[^@]+@/, '')}"
  end
end
