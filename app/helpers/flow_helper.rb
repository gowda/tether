# The nodes of a request flow, linked to their resource pages.
module FlowHelper
  # The identifier a topology node shares with its catalog item.
  def node_arn(node)
    node.attributes["arn"].presence || node.rows.first&.fetch("resource_id", nil) || node.attributes["id"]
  end

  # A resource in a flow: icon, short name, what it is. It links to its
  # details page when Tether lists it.
  def flow_node(topology, node, note: nil, warn: false)
    label = tag.span(class: "label") do
      safe_join([tag.b(topology.short_name(node)), tag.span(note || topology.kind(node))])
    end
    classes = ["node", ("warn" if warn), ("foreign" unless node.managed?)]
    content = safe_join([node_icon(node), label])
    arn = node_arn(node)
    options = { class: classes, title: topology.name(node) }
    project_context.item?(arn) ? link_to(content, resource_path_for(arn), options) : tag.div(content, **options)
  end

  def flow_support(topology, edge)
    node = edge.node
    text = "#{edge.label}: #{topology.short_name(node)}"
    arn = node_arn(node)
    content = safe_join([node_icon(node, small: true), tag.span(text)])
    options = { class: "sup", title: topology.name(node) }
    project_context.item?(arn) ? link_to(content, resource_path_for(arn), options) : tag.div(content, **options)
  end

  def owner_note(node)
    return if node.managed?

    node.owner ? "owned by #{node.owner}" : "read here, not managed"
  end
end
