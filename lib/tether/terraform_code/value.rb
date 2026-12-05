# frozen_string_literal: true

module Tether
  module TerraformCode
    # What code says about a string: one or more alternatives (a conditional
    # gives two), each made of literal text and UNKNOWN parts that only a
    # plan could fill in.
    class Value
      UNKNOWN = :unknown
      MIN_LITERAL = 3
      MAX_ALTERNATIVES = 16

      attr_reader :alternatives

      def self.literal(text) = new([[text.to_s]])
      def self.unknown = new([[UNKNOWN]])

      def initialize(alternatives)
        @alternatives = alternatives.map { |parts| compact(parts) }.uniq.first(MAX_ALTERNATIVES)
      end

      def exact?
        @alternatives.one? && @alternatives.first.none?(UNKNOWN)
      end

      # The string when it is exact; otherwise each alternative, * for unknowns.
      def text
        @alternatives.map { |parts| parts.map { |part| part == UNKNOWN ? "*" : part }.join }.join(" | ")
      end

      # Enough literal text in every alternative to tell resources apart.
      def usable?
        @alternatives.all? { |parts| parts.grep(String).sum(&:length) >= MIN_LITERAL }
      end

      def pattern
        return if exact?

        @pattern ||= Regexp.new("\\A(?:#{@alternatives.map { |parts| regexp(parts) }.join('|')})\\z")
      end

      def match?(name)
        exact? ? name == text : pattern.match?(name)
      end

      # The two values one after the other.
      def +(other)
        Value.new(@alternatives.product(other.alternatives).map { |left, right| left + right })
      end

      # Either value.
      def |(other)
        Value.new(@alternatives + other.alternatives)
      end

      # The value with each literal part changed by the block.
      def map_literals
        Value.new(@alternatives.map { |parts| parts.map { |part| part == UNKNOWN ? part : yield(part) } })
      end

      private

      def regexp(parts)
        parts.map { |part| part == UNKNOWN ? ".+" : Regexp.escape(part) }.join
      end

      def compact(parts)
        parts.each_with_object([]) do |part, joined|
          next if part == ""

          if part.is_a?(String) && joined.last.is_a?(String) then joined[-1] = joined.last + part
          elsif !(part == UNKNOWN && joined.last == UNKNOWN) then joined << part
          end
        end
      end
    end
  end
end
