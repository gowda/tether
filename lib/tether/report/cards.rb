# frozen_string_literal: true

require "digest"

module Tether
  class Report
    # Renders a Topology as cards along the request path. Load balancers,
    # target groups and ECS services are columns of top-level cards; what
    # belongs to each sits in cards inside it. A card elsewhere that points at
    # a target group or a service shows a link to that card instead of a copy.
    module Cards
      STAGES = [
        ["Load balancers", "Where requests enter", lambda { |topology|
          topology.sections.find do |s|
            s.title == "Ingress"
          end&.roots
        }],
        ["Target groups", "Where the listener rules send requests",
         ->(topology) { topology.nodes.select { |n| n.type == "aws_lb_target_group" && !n.folded } }],
        ["ECS services", "What serves the requests, and the workers beside them",
         ->(topology) { topology.nodes.select { |n| n.type == "aws_ecs_service" } }]
      ].freeze

      # Shown as their own top-level cards, so nested places link to them.
      ANCHORED = %w[aws_lb_target_group aws_ecs_service].freeze

      # Parts of a resource, shown as chips on its card rather than cards.
      CHIP_TYPES = %w[aws_iam_role_policy aws_iam_role_policy_attachment aws_sqs_queue_policy aws_sns_topic_policy
                      aws_sqs_queue_redrive_policy].freeze

      def stages(topology)
        list = STAGES.map do |title, note, finder|
          [title, note, stage_nodes(topology, finder)]
        end
        list.reject { |_, _, nodes| nodes.empty? }
      end

      # Services a target group reaches come before the workers.
      def stage_nodes(topology, finder)
        Array(finder.call(topology)).sort_by do |node|
          [node.parents.empty? ? 1 : 0, topology.short_name(node).to_s]
        end
      end

      # Sections the request path does not already show.
      def other_sections(topology)
        topology.sections.reject { |s| ["Ingress", "Services without a load balancer"].include?(s.title) }
      end

      def top_card(topology, node)
        card(topology, node, nil, [], top: true)
      end

      def card(topology, node, label, path, top: false)
        inner = path.include?(node.key) ? "" : card_children(topology, node, path + [node.key])
        anchor = top ? %( id="card-#{node_id(node)}") : ""
        classes = ["card", ("ext" unless node.managed?), ("top" if top)].compact.join(" ")
        %(<article class="#{classes}"#{anchor} data-detail="#{node_id(node)}">#{card_head(topology, node, label)}) +
          %(#{card_facts(topology, node)}#{inner}</article>)
      end

      private

      def card_head(topology, node, label)
        kind = topology.kind(node)
        icon = Icons.for_type(node.type)
        edge = label ? %(<div class="edge">#{h(label)}</div>) : ""
        image = icon ? %(<span class="#{icon}" role="img" aria-label="#{h(kind)}"></span>) : ""
        title = %(<strong title="#{h(topology.name(node))}">#{h(topology.short_name(node))}</strong>)
        "#{edge}<header>#{image}<span class=\"title\">#{title}" \
          "<span class=\"kind\">#{h(kind)} #{ownership_badge(node)}</span></span></header>"
      end

      def card_facts(topology, node)
        facts = topology.details(node).map { |text| %(<div>#{h(text)}</div>) }
        facts.concat(topology.grants(node).map { |text| %(<div class="grant">#{h(text)}</div>) })
        actions = card_actions(node)
        return "" if facts.empty? && actions.empty?

        %(<div class="facts">#{facts.join}</div>#{actions})
      end

      def card_actions(node)
        row = node.rows.first
        return "" unless row

        code = row["block"] ? %(<button type="button" class="code-btn" data-code="#{node_id(node)}">Code</button>) : ""
        %(<div class="actions">#{code}<span class="muted">#{short_commit(row, 'last_modified')}</span></div>)
      end

      def card_children(topology, node, path)
        return listener_children(topology, node, path) if node.type == "aws_lb_listener"

        chips, refs, leaves, branches = split_children(node)
        sections = [ref_links(topology, refs), tasks_html(topology, node)]
        sections.concat(branches.map { |edge| card(topology, edge.node, edge.label, path) })
        if leaves.any?
          cards = leaves.map { |edge| card(topology, edge.node, edge.label, path) }
          sections << %(<div class="row">#{cards.join}</div>)
        end
        sections << chip_groups(topology, chips)
        sections.join
      end

      def split_children(node)
        chips, rest = node.children.partition { |edge| CHIP_TYPES.include?(edge.node.type) }
        refs, rest = rest.partition { |edge| ANCHORED.include?(edge.node.type) }
        leaves, branches = rest.partition { |edge| edge.node.children.empty? }
        [chips, refs, leaves, branches]
      end

      # A listener shows its rules in priority order: each forwarding rule
      # links to its target group card, the others say what they do.
      def listener_children(topology, listener, path)
        rules = listener_rules(listener).sort_by { |rule, _| rule.attributes["priority"].to_i }
        %(<div class="rules">#{rules.map { |rule, group| rule_card(topology, rule, group, path) }.join}</div>)
      end

      # Pairs of a rule and the target group it forwards to, if any.
      def listener_rules(listener)
        groups, others = listener.children.partition { |edge| edge.node.type == "aws_lb_target_group" }
        groups.flat_map { |edge| edge.node.routes.map { |rule| [rule, edge.node] } } +
          others.map { |edge| [edge.node, nil] }
      end

      def rule_card(topology, rule, group, _path)
        target = if group
                   %(<a class="ref" href="#card-#{node_id(group)}">→ #{h(topology.short_name(group))}</a>)
                 else
                   %(<span class="muted">#{h(Topology::Describe.rule_action(rule.attributes))}</span>)
                 end
        %(<article class="card rule" data-detail="#{node_id(rule)}"><header>) +
          %(<span class="prio">#{rule.attributes['priority']}</span>) +
          %(<span class="title"><strong>#{h(topology.route(rule))}</strong></span></header>) +
          %(<div class="rule-foot"><div class="facts">#{target}</div>#{card_actions(rule)}</div></article>)
      end
    end
  end
end
