# frozen_string_literal: true

require "open3"

module Tether
  module Collectors
    # Finds the resource block of each state address in the repository,
    # records where it is and its code on the release branch, and every
    # commit on that branch that touched it.
    class History
      MARKER = "@@tether@@"
      Location = Struct.new(:path, :first_line, :last_line, :code, keyword_init: true)
      Result = Struct.new(:environment, :branch, :addresses, :located, keyword_init: true)

      def initialize(store:)
        @store = store
      end

      def collect(repository)
        @collection_files = {}
        repository.branches.filter_map do |environment, branch|
          addresses = @store.block_addresses(repository.name, environment)
          next if addresses.empty?

          revision = git(repository.path, "rev-parse", branch).strip
          located = locations(repository, revision, addresses)
          rows = located.flat_map { |address, location| commits(repository, branch, address, location) }
          @store.replace_history(repository.name, environment, rows)
          @store.replace_blocks(repository.name, environment, block_rows(branch, revision, located))
          Result.new(environment: environment, branch: branch, addresses: addresses.size, located: located.size)
        end
      ensure
        @collection_files = nil
      end

      def locate(repository, branch, block_address)
        tokens = block_address.split(".")
        dir = normalize(repository.terraform_dir)
        while tokens.first == "module"
          dir = module_dir(repository.path, branch, dir, tokens[1])
          return nil unless dir

          tokens = tokens.drop(2)
        end
        type, name = tokens
        find_block(repository.path, branch, dir, type, name)
      end

      private

      def locations(repository, branch, addresses)
        addresses.to_h { |address| [address, locate(repository, branch, address)] }.compact
      end

      def block_rows(branch, revision, located)
        located.map do |address, location|
          { block_address: address, branch: branch, sha: revision, path: location.path,
            first_line: location.first_line, last_line: location.last_line, code: location.code }
        end
      end

      def commits(repository, branch, block_address, location)
        log(repository.path, branch, location).map do |commit|
          commit.merge(branch: branch, block_address: block_address)
        end
      end

      def log(path, branch, location)
        range = "#{location.first_line},#{location.last_line}:#{location.path}"
        output = git(path, "log", "--format=#{MARKER}%H%x1f%aI%x1f%an%x1f%s", "-L", range, branch)
        output.each_line.filter_map do |line|
          next unless line.start_with?(MARKER)

          sha, authored_at, author, subject = line.delete_prefix(MARKER).chomp.split("\x1f", 4)
          { sha: sha, authored_at: authored_at, author: author, subject: subject.to_s }
        end
      end

      def module_dir(path, branch, dir, module_name)
        parsed_files(path, branch, dir).each do |file|
          source = file.first
          call = source.module_calls.find { |entry| entry.name == module_name }
          next unless call

          relative = call.arguments["source"].to_s[/\A"([^"]+)"\z/, 1]
          return normalize(File.join(dir, relative)) if relative&.start_with?("./", "../")

          return nil
        end
        nil
      end

      def find_block(path, branch, dir, type, name)
        parsed_files(path, branch, dir).each do |source, text|
          resource = source.resources.find { |entry| entry.type == type && entry.name == name }
          next unless resource

          return location(resource, text)
        end
        nil
      end

      def location(resource, text)
        lines = text.lines[(resource.first_line - 1)...resource.last_line]
        Location.new(path: resource.path, first_line: resource.first_line, last_line: resource.last_line,
                     code: lines.join)
      end

      def parsed_files(path, branch, dir)
        tf_files(path, branch, dir).lazy.map { |file| parsed_file(path, branch, file) }
      end

      def parsed_file(path, revision, file)
        load_file = lambda do
          text = git(path, "show", "#{revision}:#{file}")
          [TerraformCode::Source.new(file, text), text]
        end
        return load_file.call unless @collection_files

        @collection_files.fetch([path, revision, file]) { |key| @collection_files[key] = load_file.call }
      end

      def tf_files(path, branch, dir)
        spec = dir == "." ? [] : ["--", "#{dir}/"]
        git(path, "ls-tree", "--name-only", branch, *spec).lines.map(&:chomp).select { |f| f.end_with?(".tf") }
      end

      def normalize(dir)
        parts = []
        dir.split("/").each do |part|
          next if part.empty? || part == "."

          part == ".." ? parts.pop : parts << part
        end
        parts.empty? ? "." : parts.join("/")
      end

      def git(path, *args)
        output, error, status = Open3.capture3("git", "-C", path, *args)
        raise Error, "git #{args.first} failed in #{path}: #{error.strip}" unless status.success?

        output
      end
    end
  end
end
