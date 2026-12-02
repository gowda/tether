# frozen_string_literal: true

module Tether
  class Topology
    # Every name in a repository tab repeats the repository and the
    # environment. Short names leave them out.
    module ShortNames
      # Names that read as addresses keep every part: a host, a rule, a port.
      FULL_NAME_TYPES = %w[aws_lb_listener aws_lb_listener_rule aws_route53_record aws_route53_health_check
                           aws_iam_role_policy_attachment].freeze

      # The name without the repository and environment, which every name in
      # the tab repeats: shop-develop-web reads as web. The full
      # name stays available as name(node).
      def short_name(node)
        full = name(node).to_s
        return full if FULL_NAME_TYPES.include?(node.type)

        case node.type
        when "aws_appautoscaling_target" then strip_affixes(full.split("/").last)
        when "aws_sns_topic_subscription" then subscription_name(node, full)
        else strip_affixes(full)
        end
      end

      def strip_affixes(text)
        short = strip_tokens(text, name_tokens)
        # A name that is only the repository and environment keeps the
        # repository: shop-develop reads as shop.
        short = strip_tokens(text, [@environment.to_s].reject(&:empty?)) if short.empty? || short == "/"
        short.empty? ? text : short
      end

      def strip_tokens(text, tokens)
        short = tokens.reduce(text) do |result, token|
          result.gsub(/(?<![a-z0-9])#{Regexp.escape(token)}(?![a-z0-9])/i, "")
        end
        short.gsub(%r{[-_]+(?=[./:])|(?<=/)[-_]+}, "").gsub(/([-_])[-_]+/, '\\1').gsub(/\A[-_]+|[-_]+\z/, "")
      end

      private

      # A subscription to a queue reads as the queue: sqs session-events.fifo.
      def subscription_name(node, full)
        endpoint = node.attributes["endpoint"].to_s
        return full unless endpoint.start_with?("arn:")

        "#{node.attributes['protocol']} #{strip_affixes(endpoint.split(':').last)}"
      end

      def name_tokens
        @name_tokens ||= begin
          repository = @repository.to_s
          [repository, repository.tr("_", "-"), repository.delete("_-"), @environment.to_s]
            .reject(&:empty?).uniq.sort_by { |token| -token.size }
        end
      end
    end
  end
end
