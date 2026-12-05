# frozen_string_literal: true

module Tether
  module TerraformCode
    # The modules of one repository. Each folder is a module; a folder that
    # no module call points to is a root. A local module is read once per
    # call, with the call's arguments as its variables, so one block in a
    # module gives a block per call: module.worker.aws_ecs_task_definition.this.
    class Configuration
      MAX_DEPTH = 5
      META_ARGUMENTS = %w[source version count for_each providers depends_on].freeze
      TAG_ENTRY = %r{\A(?:"([^"]+)"|([\w./-]+))\s*[=:]\s*(.+)\z}m

      # Where a module is read: its address prefix, whether any call on the
      # way repeats it, and how deep the calls go.
      Placement = Struct.new(:prefix, :repeated, :depth) do
        def inside(call)
          Placement.new("#{prefix}module.#{call.name}.", repeated || call.repeated, depth + 1)
        end
      end

      def initialize(files)
        @files = files
        @folders = files.map { |path, text| Source.new(path, linked_text(path, text)) }
                        .group_by { |source| File.dirname(source.path) }
      end

      def blocks
        roots.flat_map { |folder| module_blocks(folder, {}, Placement.new("", false, 0)) }
      end

      private

      def roots
        called = @folders.flat_map do |folder, sources|
          sources.flat_map(&:module_calls).filter_map do |c|
            child(folder, c)
          end
        end
        @folders.keys - called
      end

      def module_blocks(folder, variables, placement)
        sources = @folders.fetch(folder, [])
        scope = Scope.new(locals: sources.map(&:locals).reduce({}, :merge), variables: variables)
        blocks = sources.flat_map(&:resources).map { |resource| block(resource, placement, scope) }
        return blocks if placement.depth >= MAX_DEPTH

        blocks + sources.flat_map(&:module_calls).flat_map do |call|
          called_blocks(folder, call, scope, placement)
        end
      end

      def called_blocks(folder, call, scope, placement)
        folder_of_call = child(folder, call) or return []
        variables = call_variables(folder_of_call, call, scope)
        module_blocks(folder_of_call, variables, placement.inside(call))
      end

      def block(resource, placement, scope)
        arguments = resource.arguments.except("tags", "tags_all", *Source::REPEATERS)
        Block.new(type: resource.type, name: resource.name, module_path: placement.prefix, path: resource.path,
                  first_line: resource.first_line, last_line: resource.last_line,
                  arguments: usable(arguments.transform_values { |raw| Expression.evaluate(raw, scope) }),
                  tags: usable(tags(resource.arguments["tags"], scope)),
                  repeated: placement.repeated || resource.repeated)
      end

      # A module's variables: their defaults, then what the call passes.
      def call_variables(folder, call, scope)
        defaults = @folders.fetch(folder, []).flat_map { |source| source.variables.to_a }.to_h.compact
        given = call.arguments.except(*META_ARGUMENTS)
        defaults.transform_values { |raw| Expression.evaluate(raw, Scope.new) }
                .merge(given.transform_values { |raw| Expression.evaluate(raw, scope) })
      end

      # Tags written as a map, or as maps merged together; later maps win.
      def tags(raw, scope)
        return {} if raw.nil?

        tag_maps(raw).flat_map { |map| Syntax.split_top(map[1...-1], ",\n") }
                     .filter_map { |entry| entry.match(TAG_ENTRY) }
                     .to_h { |match| [match[1] || match[2], Expression.evaluate(match[3], scope)] }
      end

      def tag_maps(raw)
        merged = raw.start_with?("merge(") && Syntax.closing(raw, 5) == raw.length - 1
        maps = merged ? Syntax.split_top(raw[6...-1], ",") : [raw]
        maps.select { |map| map.start_with?("{") && Syntax.closing(map, 0) == map.length - 1 }
      end

      def usable(values)
        values.select { |_key, value| value.usable? }
      end

      # The folder a module call reads, when its source is a local path.
      def child(folder, call)
        path = call.arguments["source"].to_s[%r{\A"(\.\.?/[^"]*)"\z}, 1] or return
        resolved = expand(folder, path)
        resolved if @folders.key?(resolved)
      end

      # git keeps a symbolic link as the path it points to: read that file.
      def linked_text(path, text)
        target = text.to_s.strip
        return text unless target.end_with?(".tf") && !target.match?(/[\s{}]/)

        @files.fetch(expand(File.dirname(path), target), text)
      end

      def expand(folder, relative)
        File.expand_path(relative, File.join("/", folder)).delete_prefix("/")
      end
    end
  end
end
