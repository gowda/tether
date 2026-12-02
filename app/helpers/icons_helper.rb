# frozen_string_literal: true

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

  private

  def abbreviation(name)
    name.to_s.delete_prefix("aws_").split(/[_:-]/).first.to_s.upcase[0, 4]
  end

  def icon_file(type, service)
    name = type && Tether::Icons::TYPES[type]
    return "icons/#{name}.svg" if name && File.exist?(ICON_DIR.join("#{name}.svg"))
    return "icons/services/#{service}.svg" if service && File.exist?(ICON_DIR.join("services", "#{service}.svg"))

    nil
  end
end
