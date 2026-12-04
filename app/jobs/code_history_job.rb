# frozen_string_literal: true

# Reads the code of a repository: which AWS resources its blocks describe,
# then where each block in state is, and every commit that touched it, on
# each environment branch.
class CodeHistoryJob < TrackedJob
  limits_concurrency key: ->(repository, *) { "history-#{repository.id}" }, duration: COLLECTION_LIMIT

  def perform(repository, sync_run_id: nil)
    track(sync_run_id: sync_run_id) do |run|
      project_context = ProjectContext.new(repository.project)
      RepositoryCheckout.new(repository).open do |path|
        map_code(repository, project_context, run, path)
        read_history(repository, project_context, run, path)
      end
    end
  end

  private

  def run_target(repository, *)
    [repository.project, "history", repository.name]
  end

  def map_code(repository, project_context, run, path)
    results = CodeMap.new(repository, project_context: project_context).refresh(path, commit: method(:commit_source))
    results.each do |result|
      levels = CodeMapping::LEVELS.filter_map { |level| "#{result.levels[level]} #{level}" if result.levels[level] }
      run.say("#{result.environment.presence || 'all environments'} (#{result.branch}): " \
              "#{result.blocks} blocks, #{levels.join(', ').presence || 'none found in AWS'}")
    end
  end

  def read_history(repository, project_context, run, path)
    config_repository = project_context.config.repository(repository.name)
    config_repository.path = path
    store = IndexStore.new(repository.project, commit: method(:commit_source))
    Tether::Collectors::History.new(store: store).collect(config_repository).each do |result|
      run.say("#{result.environment} (#{result.branch}): #{result.located} of #{result.addresses} blocks found")
    end
  end
end
