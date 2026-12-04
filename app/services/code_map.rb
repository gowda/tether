# frozen_string_literal: true

require "open3"

# Reads the Terraform code of a repository on each environment branch and
# keeps a CodeMapping for every block that describes AWS resources. A
# person's confirmation stays while the block still fits that resource.
class CodeMap
  Result = Struct.new(:environment, :branch, :blocks, :levels, keyword_init: true)

  def initialize(repository, project_context: ProjectContext.new(repository.project))
    @repository = repository
    @project_context = project_context
  end

  def refresh(path, commit: ->(&write) { write.call })
    configured_branches = branches
    results = configured_branches.map { |environment, branch| refresh_branch(path, environment, branch, commit) }
    commit.call { @repository.code_mappings.where.not(environment: configured_branches.keys).delete_all }
    results
  end

  # Each environment's branch, or the default branch for every environment.
  def branches
    @repository.branches.presence || { "" => @repository.default_branch.presence || "HEAD" }
  end

  private

  def refresh_branch(path, environment, branch, commit)
    sources = files(path, branch)
    blocks = Tether::TerraformCode.blocks(sources)
    matcher = CodeMatcher.new(repository: @repository.name, environment: environment,
                              inventory: @project_context.store.inventory,
                              state_rows: @project_context.store.state_rows)
    matches = matcher.match(blocks)
    head = head_commit(path, branch)
    commit.call { save(environment, branch, head, sources, matches) }
    Result.new(environment: environment, branch: branch, blocks: blocks.size, levels: matches.map(&:level).tally)
  end

  def files(path, branch)
    dir = @repository.terraform_dir.to_s.delete_prefix("./").delete_suffix("/")
    listing = git(path, "ls-tree", "-r", "--name-only", branch, *(dir.empty? || dir == "." ? [] : ["--", dir]))
    listing.lines.map(&:chomp).select { |file| file.end_with?(".tf") }
           .index_with { |file| git(path, "show", "#{branch}:#{file}") }
  end

  # The commit the branch points to, in the shape of the history timeline.
  def head_commit(path, branch)
    sha, subject, author, authored_at = git(path, "log", "-1", "--format=%H%x1f%s%x1f%an%x1f%aI",
                                            branch).chomp.split("\x1f")
    { "sha" => sha, "subject" => subject, "author" => author, "authored_at" => authored_at }
  end

  def save(environment, branch, commit, sources, matches)
    read = { branch: branch, commit: commit, read_at: Time.current }
    existing = @repository.code_mappings.where(environment: environment).index_by { |m| [m.path, m.block_address] }
    CodeMapping.transaction do
      matches.each do |match|
        block = match.block
        mapping = existing.delete([block.path, block.address]) ||
                  @repository.code_mappings.new(environment: environment, path: block.path,
                                                block_address: block.address)
        save_mapping(mapping, match, read, sources[block.path])
      end
      existing.each_value(&:destroy!)
    end
  end

  def save_mapping(mapping, match, read, source)
    block = match.block
    mapping.assign_attributes(project: @repository.project, terraform_type: block.type,
                              first_line: block.first_line, last_line: block.last_line, candidates: match.candidates,
                              code: source.lines[(block.first_line - 1)...block.last_line].join, **read)
    unless keeps_confirmation?(mapping, match)
      mapping.assign_attributes(level: match.level, arns: match.arns,
                                confirmed_by: match.level == "confirmed" ? "state" : nil)
    end
    mapping.save!
  end

  def keeps_confirmation?(mapping, match)
    mapping.confirmed_by == "person" && match.level != "confirmed" && (mapping.arns - match.candidates).empty?
  end

  def git(path, *args)
    output, error, status = Open3.capture3("git", "-C", path, *args)
    raise Tether::Error, "git #{args.first} failed: #{error.strip}" unless status.success?

    output
  end
end
