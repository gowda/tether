# frozen_string_literal: true

module Tether
  module TerraformCode
    # The top-level blocks of one file: resources, locals, variables and
    # module calls. Each argument keeps the raw text of its expression, even
    # when it runs over several lines; nested blocks are skipped.
    class Source
      Resource = Struct.new(:type, :name, :path, :first_line, :last_line, :arguments, :repeated, keyword_init: true)
      ModuleCall = Struct.new(:name, :arguments, :repeated, keyword_init: true)

      HEADER = /\A\s*([a-z_]+)((?:\s+"[^"]*")*)\s*\{/
      ARGUMENT = /\A\s*([\w-]+)\s*=\s*(.*)\z/m
      REPEATERS = %w[count for_each].freeze

      attr_reader :path, :resources, :locals, :variables, :module_calls

      def initialize(path, text)
        @path = path
        @resources = []
        @locals = {}
        @variables = {}
        @module_calls = []
        read(text.to_s.lines)
      end

      private

      def read(lines)
        @block = nil
        @argument = nil
        @heredoc = nil
        @block_comment = false
        @depth = 0
        lines.each_with_index { |line, index| read_line(line, index + 1) }
      end

      def read_line(line, number)
        if @heredoc
          @heredoc = nil if line.strip == @heredoc
          return
        end

        code = strip_comment(line)
        @heredoc = code[/<<-?([\w-]+)\s*\z/, 1]
        open_line(code, number)
        @depth += Syntax.balance(code)
        close_argument if @argument && @depth <= 1
        close_block(number) if @block && @depth <= 0
      end

      def open_line(code, number)
        if @argument
          @argument[:raw] = "#{@argument[:raw]}\n#{code}"
        elsif @depth.zero? && (header = code.match(HEADER))
          labels = header[2].scan(/"([^"]*)"/).flatten
          @block = { kind: header[1], labels: labels, first_line: number, arguments: {} }
          @argument = start_argument(header.post_match.sub(/\}\s*\z/, ""))
        elsif @block && @depth == 1
          @argument = start_argument(code)
        end
      end

      def close_argument
        @block[:arguments][@argument[:key]] = @argument[:raw].strip if @block
        @argument = nil
      end

      def close_block(number)
        finish(@block, number)
        @block = nil
        @depth = 0
      end

      def start_argument(code)
        match = code.match(ARGUMENT) or return
        { key: match[1], raw: match[2] }
      end

      def finish(block, last_line)
        labels = block[:labels]
        arguments = block[:arguments]
        repeated = REPEATERS.any? { |key| arguments.key?(key) }
        case block[:kind]
        when "resource"
          @resources << Resource.new(type: labels[0], name: labels[1], path: @path, first_line: block[:first_line],
                                     last_line: last_line, arguments: arguments, repeated: repeated)
        when "locals" then @locals.merge!(arguments)
        when "variable" then @variables[labels[0]] = arguments["default"]
        when "module" then @module_calls << ModuleCall.new(name: labels[0], arguments: arguments, repeated: repeated)
        end
      end

      def strip_comment(line)
        code = []
        cursor = 0
        while cursor < line.length
          if @block_comment
            ending = line.index("*/", cursor)
            break unless ending

            @block_comment = false
            cursor = ending + 2
          else
            start = comment_start(line, cursor)
            code << line[cursor...start]
            break unless start && line[start, 2] == "/*"

            code << " "
            @block_comment = true
            cursor = start + 2
          end
        end
        code.join.chomp
      end

      def comment_start(line, cursor)
        Syntax.each_char(line, cursor) do |char, index|
          return index if char == "#" || line[index, 2] == "//" || line[index, 2] == "/*"
        end
        nil
      end
    end
  end
end
