# AWS Architecture Icons for resources and flow nodes, and small inline
# SVG icons.
module IconsHelper
  ICON_DIR = Rails.root.join("app/assets/images/icons")

  # An AWS Architecture Icon for a Terraform type or a service, or a short
  # text badge when there is none.
  def aws_icon(type: nil, service: nil, small: false, fallback: nil)
    file = icon_file(type, service)
    classes = small ? "ico ico-s" : "ico"
    content = file ? image_tag(file, alt: "") : (fallback || abbreviation(type || service))
    tag.span(content, class: classes, "aria-hidden": true)
  end

  def abbreviation(name)
    name.to_s.delete_prefix("aws_").split(/[_:-]/).first.to_s.upcase[0, 4]
  end

  def check_icon
    tag.svg(safe_join([tag.circle(cx: 12, cy: 12, r: 11, fill: "currentColor"),
                       tag.path(d: "M7 12.5l3.5 3.5L17 9", fill: "none", stroke: "#fff", "stroke-width": 2.5,
                                "stroke-linecap": "round", "stroke-linejoin": "round")]),
            width: "1em", height: "1em", viewBox: "0 0 24 24", "aria-hidden": true)
  end

  def item_icon(item, small: true)
    if item.resource_type.to_s.start_with?("aws_")
      aws_icon(type: item.resource_type, service: item.service, small: small)
    else
      aws_icon(service: item.service, small: small, fallback: abbreviation(item.service))
    end
  end

  def node_icon(node, small: false)
    aws_icon(type: node.type, service: Tether::Catalog.service_for_terraform_type(node.type), small: small)
  end

  # A 24px stroke icon drawn at 14px, for use inside buttons.
  def stroke_icon(klass, *shapes)
    tag.svg(safe_join(shapes), class: klass, width: 14, height: 14, viewBox: "0 0 24 24", fill: "none",
                               stroke: "currentColor", "stroke-width": 2, "stroke-linecap": "round",
                               "stroke-linejoin": "round", "aria-hidden": true)
  end

  private

  def icon_file(type, service)
    name = type && Tether::Icons::TYPES[type]
    return "icons/#{name}.svg" if name && File.exist?(ICON_DIR.join("#{name}.svg"))
    return "icons/services/#{service}.svg" if service && File.exist?(ICON_DIR.join("services", "#{service}.svg"))

    nil
  end
end
