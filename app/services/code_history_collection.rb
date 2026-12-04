# frozen_string_literal: true

# Maps repository code and collects the history of its state blocks.
class CodeHistoryCollection
  def run(repository, run, commit:)
    @commit = commit
    project_context = ProjectContext.new(repository.project)
    RepositoryCheckout.new(repository).open do |path|
      map_code(repository, project_context, run, path)
      read_history(repository, project_context, run, path)
    end
  end

  private

  def map_code(repository, project_context, run, path)
    results = CodeMap.new(repository, project_context: project_context).refresh(path, commit: @commit)
    results.each do |result|
      levels = CodeMapping::LEVELS.filter_map { |level| "#{result.levels[level]} #{level}" if result.levels[level] }
      run.say("#{result.environment.presence || 'all environments'} (#{result.branch}): " \
              "#{result.blocks} blocks, #{levels.join(', ').presence || 'none found in AWS'}")
    end
  end

  def read_history(repository, project_context, run, path)
    config_repository = project_context.config.repository(repository.name)
    config_repository.path = path
    store = IndexStore.new(repository.project, commit: @commit)
    Tether::Collectors::History.new(store: store).collect(config_repository).each do |result|
      run.say("#{result.environment} (#{result.branch}): #{result.located} of #{result.addresses} blocks found")
    end
  end
end
