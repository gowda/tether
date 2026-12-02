# frozen_string_literal: true

module Tether
  class Report
    # One details page per resource in a repository tab, shown over the view
    # when the address bar names it (#r-...). It holds what a card has no
    # room for: identifiers, every commit, tags, the Terraform code, and the
    # resources on either side of it.
    module Details
      def detail_nodes(topology)
        topology.nodes.select { |node| node.managed? || node.children.any? || node.parents.any? }
      end

      def detail_html(topology, node)
        title = "#{type_icon(node)}#{h(topology.short_name(node))} " \
                "<span class=\"kind\">#{h(topology.kind(node))}</span>#{ownership_badge(node)}"
        body = "#{detail_facts(topology, node)}#{detail_state(node)}#{detail_links(topology, node)}#{detail_tags(node)}"
        %(<section class="detail" id="#{node_id(node)}" hidden><div class="detail-bar">) +
          %(<a href="#" data-back>← Back to the view</a></div><h2>#{title}</h2>#{body}</section>)
      end

      private

      def type_icon(node)
        icon = Icons.for_type(node.type)
        icon ? %(<span class="#{icon}" aria-hidden="true"></span> ) : ""
      end

      def detail_facts(topology, node)
        rows = fact_pairs(topology, node).reject { |_, value| value.to_s.empty? }.map do |label, value|
          %(<tr><th>#{h(label)}</th><td><code class="arn">#{h(value)}</code></td></tr>)
        end
        %(<table class="facts-table">#{rows.join}</table>)
      end

      def fact_pairs(topology, node)
        a = node.attributes
        facts = [["Name", topology.name(node)], ["ARN", a["arn"]], ["ID", a["id"] == a["arn"] ? nil : a["id"]],
                 ["Managed by", node.owner]]
        facts.concat(topology.details(node).map { |text| ["", text] })
        facts.concat(topology.statements(node).map { |text| ["Allows", text] })
        facts + topology.grants(node).map { |text| ["Access", text] }
      end

      def detail_state(node)
        node.rows.map do |row|
          commits = row["timeline"].map { |commit| %(<li>#{commit_html(row['repository'], commit)}</li>) }
          %(<h3>Terraform</h3><p><code>#{h(row['address'])}</code> <span class="muted">#{h(row['environment'])} · ) +
            %(#{h(row['state_key'])}</span></p>#{code_html(row, open: true)}) +
            %(<h3>History <span class="muted">#{commits.size}</span></h3><ol class="timeline">#{commits.join}</ol>)
        end.join
      end

      def detail_links(topology, node)
        from = node.parents.map { |edge| link_item(topology, edge.node, edge.label) }
        to = node.children.map { |edge| link_item(topology, edge.node, edge.label) }
        to.concat(node.routes.map { |rule| link_item(topology, rule, "route") })
        sections = []
        sections << %(<h3>Reached from</h3><ul class="links">#{from.join}</ul>) if from.any?
        sections << %(<h3>Leads to</h3><ul class="links">#{to.join}</ul>) if to.any?
        sections.join
      end

      def link_item(topology, node, label)
        %(<li><span class="edge">#{h(label)}</span> #{type_icon(node)}) +
          %(<a href="##{node_id(node)}">#{h(topology.short_name(node))}</a> ) +
          %(<span class="kind">#{h(topology.kind(node))}</span></li>)
      end

      def detail_tags(node)
        tags = node.rows.first&.fetch("tags", nil) || {}
        return "" if tags.empty?

        chips = tags.sort.map { |key, value| %(<span class="tag">#{h(key)}=#{h(value)}</span>) }
        %(<h3>Tags</h3><p>#{chips.join}</p>)
      end
    end
  end
end
