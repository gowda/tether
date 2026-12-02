# frozen_string_literal: true

module Tether
  module TerraformCode
    # The value of one expression in a scope: strings with interpolations,
    # numbers and booleans, local.* and var.*, lower/upper, parentheses and
    # conditionals. Anything else, as a resource attribute or a function the
    # code alone cannot run, is unknown.
    class Expression
      REFERENCE = /\A(local|var)\.([A-Za-z_][\w-]*)\z/
      CALL = /\A([a-z]\w*)\(/
      LITERAL = /\A(?:-?\d+(?:\.\d+)?|true|false)\z/
      STRING_FUNCTIONS = { "lower" => :downcase, "upper" => :upcase, "tostring" => :itself }.freeze
      COMPARISONS = %w[== !=].freeze

      def self.evaluate(raw, scope)
        new(scope).evaluate(raw)
      end

      def initialize(scope)
        @scope = scope
      end

      def evaluate(raw)
        source = raw.to_s.strip
        question = Syntax.top_level_index(source, "?")
        colon = question && Syntax.top_level_index(source, ":", question + 1)
        return conditional(source[0...question], source[(question + 1)...colon], source[(colon + 1)..]) if colon
        return Value.unknown if question

        primary(source)
      end

      private

      # The branch the condition picks when it is known, otherwise either.
      def conditional(condition, when_true, when_false)
        case decide(condition)
        when true then evaluate(when_true)
        when false then evaluate(when_false)
        else evaluate(when_true) | evaluate(when_false)
        end
      end

      # true or false when both sides of == or != are known exactly.
      def decide(condition)
        operator = COMPARISONS.find { |token| Syntax.top_level_index(condition, token) } or return
        index = Syntax.top_level_index(condition, operator)
        left = evaluate(condition[0...index])
        right = evaluate(condition[(index + operator.length)..])
        return unless left.exact? && right.exact?

        (left.text == right.text) == (operator == "==")
      end

      def primary(source)
        if wrapped?(source, '"') then template(source[1...-1])
        elsif source.match?(LITERAL) then Value.literal(source)
        elsif (reference = source.match(REFERENCE)) then reference_value(*reference.captures)
        elsif wrapped?(source, "(") then evaluate(source[1...-1])
        elsif (function = source[CALL,
                                 1]) && wrapped?(source[function.length..], "(") then function_value(function, source)
        else Value.unknown
        end
      end

      def reference_value(kind, name)
        kind == "local" ? @scope.local(name) : @scope.var(name)
      end

      def function_value(function, source)
        method = STRING_FUNCTIONS[function] or return Value.unknown
        arguments = Syntax.split_top(source[(function.length + 1)...-1], ",")
        return Value.unknown unless arguments.one?

        evaluate(arguments.first).map_literals { |text| text.public_send(method) }
      end

      # Whether the text is one string, or one bracketed group, end to end.
      def wrapped?(source, opening)
        return false unless source.start_with?(opening)

        close = opening == '"' ? Syntax.closing_quote(source, 0) : Syntax.closing(source, 0)
        close == source.length - 1
      end

      # The body of a quoted string: literal text and ${...} interpolations.
      def template(body)
        parts = template_parts(body) or return Value.unknown
        parts.reduce(Value.literal("")) do |value, (kind, text)|
          value + (kind == :literal ? Value.literal(unescape(text.join)) : evaluate(text))
        end
      end

      # The template split into [:literal, fragments] and [:expression, text]
      # parts, or nil when it holds a directive or an unclosed interpolation.
      def template_parts(body)
        parts = [[:literal, []]]
        index = 0
        index = template_step(body, index, parts) or return while index < body.length
        parts
      end

      def template_step(body, index, parts)
        if body[index, 3] == "$${"
          parts.last[1] << "${"
          index + 3
        elsif body[index, 2] == "${"
          close = Syntax.closing(body, index + 1) or return
          parts.push([:expression, body[(index + 2)...close]], [:literal, []])
          close + 1
        elsif body[index, 2] != "%{"
          parts.last[1] << body[index]
          index + 1
        end
      end

      def unescape(text)
        text.gsub(/\\(.)/) { Regexp.last_match(1) == "n" ? "\n" : Regexp.last_match(1) }
      end
    end
  end
end
