# frozen_string_literal: true

module Tether
  module TerraformCode
    # Finds brackets, separators and string ends in the text of an
    # expression, skipping what is inside strings and interpolations.
    module Syntax
      OPENING = "([{"
      CLOSING = ")]}"
      INTERPOLATIONS = ["${", "%{"].freeze

      module_function

      # The index of the quote that ends the string opening at start.
      def closing_quote(text, start)
        index = start + 1
        while index < text.length
          char = text[index]
          if char == "\\"
            index += 2
            next
          end
          return index if char == '"'

          if INTERPOLATIONS.include?(text[index, 2])
            close = closing(text, index + 1) or return
            index = close + 1
            next
          end
          index += 1
        end
        nil
      end

      # The index of the bracket that closes the one at open.
      def closing(text, open)
        depth = 0
        each_char(text, open) do |char, index|
          depth += 1 if OPENING.include?(char)
          next unless CLOSING.include?(char)

          depth -= 1
          return index if depth.zero?
        end
        nil
      end

      # The first index of token outside brackets and strings, from an index on.
      def top_level_index(text, token, from = 0)
        depth = 0
        each_char(text) do |char, index|
          return index if depth.zero? && index >= from && text[index, token.length] == token

          depth += 1 if OPENING.include?(char)
          depth -= 1 if CLOSING.include?(char)
        end
        nil
      end

      # The parts of text between separators outside brackets and strings.
      def split_top(text, separators)
        parts = []
        depth = 0
        start = 0
        each_char(text) do |char, index|
          depth += 1 if OPENING.include?(char)
          depth -= 1 if CLOSING.include?(char)
          next unless depth.zero? && separators.include?(char)

          parts << text[start...index]
          start = index + 1
        end
        (parts << text[start..]).map(&:strip).reject(&:empty?)
      end

      # Brackets opened minus brackets closed, outside strings.
      def balance(text)
        count = 0
        each_char(text) do |char, _index|
          count += 1 if OPENING.include?(char)
          count -= 1 if CLOSING.include?(char)
        end
        count
      end

      # Yields each character outside strings, with its index. A string left
      # open runs to the end of the text.
      def each_char(text, from = 0)
        index = from
        while index < text.length
          if text[index] == '"'
            close = closing_quote(text, index) or return
            index = close + 1
            next
          end
          yield text[index], index
          index += 1
        end
      end
    end
  end
end
