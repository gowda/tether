# frozen_string_literal: true

module Tether
  class Topology
    module ListenerRules
      def default_target_groups(listener)
        forward_targets(listener.attributes["default_action"]).filter_map { |arn| lookup("aws_lb_target_group", arn) }
      end

      # Each rule with the target group it forwards to, in priority order.
      def listener_rules(listener)
        pairs = listener.children.flat_map { |edge| rule_pairs(edge.node, listener) }
        pairs.sort_by { |rule, _| rule.attributes["priority"].to_i } +
          default_target_groups(listener).map { |group| [nil, group] }
      end

      private

      def rule_pairs(node, listener)
        case node.type
        when "aws_lb_target_group"
          node.routes.filter_map { |rule| [rule, node] if rule.attributes["listener_arn"] == listener.arn }
        when "aws_lb_listener_rule"
          [[node, nil]]
        else []
        end
      end
    end
  end
end
