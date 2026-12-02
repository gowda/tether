# The Tether brand: logo, favicon and touch icon.
module BrandHelper
  # Production shows the Tether brand; every other environment shows the
  # -dev versions, so a local or test page is never mistaken for the live one.
  def brand_file(name)
    return name if Rails.env.production?

    name.start_with?("/") ? "/dev#{name}" : name.sub(/(\.\w+)\z/, "-dev\\1")
  end

  def brand_icon_tags
    safe_join([tag.link(rel: "icon", href: brand_file("/favicon.ico"), sizes: "32x32"),
               tag.link(rel: "icon", href: brand_file("/icon.svg"), type: "image/svg+xml"),
               tag.link(rel: "apple-touch-icon", href: brand_file("/apple-touch-icon.png"))], "\n")
  end

  def brand_lockup
    image_tag(brand_file("tether-lockup.svg"), alt: "Tether", height: 24)
  end
end
