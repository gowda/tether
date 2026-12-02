# frozen_string_literal: true

module Tether
  module TerraformCode
    # The names one module can refer to: its locals, resolved on first use,
    # and the values of its variables. Anything else is unknown.
    class Scope
      def initialize(locals: {}, variables: {})
        @locals = locals
        @variables = variables
        @values = {}
        @resolving = []
      end

      def local(name)
        return @values[name] if @values.key?(name)

        raw = @locals[name]
        return Value.unknown if raw.nil? || @resolving.include?(name)

        begin
          @resolving << name
          @values[name] = Expression.evaluate(raw, self)
        ensure
          @resolving.delete(name)
        end
      end

      def var(name)
        @variables.fetch(name) { Value.unknown }
      end
    end
  end
end
