# Reads the code of a repository: which AWS resources its blocks describe,
# then where each block in state is, and every commit that touched it, on
# each environment branch.
class CodeHistoryJob < TrackedJob
  limits_concurrency key: ->(repository) { "history-#{repository.id}" }

  def perform(repository)
    track(repository.project, "history", repository.name) do |run|
      workspace = Workspace.new(repository.project)
      map_code(repository, workspace, run)
      read_history(repository, workspace, run)
    end
  end

  private

  def map_code(repository, workspace, run)
    path = RepositoryCheckout.new(repository).prepare
    CodeMap.new(repository, workspace: workspace).refresh(path).each do |result|
      levels = CodeMapping::LEVELS.filter_map { |level| "#{result.levels[level]} #{level}" if result.levels[level] }
      run.say("#{result.environment.presence || 'all environments'} (#{result.branch}): " \
              "#{result.blocks} blocks, #{levels.join(', ').presence || 'none found in AWS'}")
    end
  end

  def read_history(repository, workspace, run)
    config_repository = workspace.config.repository(repository.name)
    Tether::Collectors::History.new(store: workspace.store).collect(config_repository).each do |result|
      run.say("#{result.environment} (#{result.branch}): #{result.located} of #{result.addresses} blocks found")
    end
  end
end
