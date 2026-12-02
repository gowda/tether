module ApplicationHelper
  # Application names are free text, such as owner/name; the address uses
  # a slug of the name.
  def application_path(name, **params)
    application_slug_path(name.to_s.parameterize, **params)
  end

  # "Succeeded" with a check, "Failed" in red, otherwise the state as it is.
  def run_status(run)
    style = { "succeeded" => "ok", "failed" => "bad" }[run.status]
    tag.span(class: ["status", style]) do
      safe_join([run.status.capitalize, (check_icon if run.status == "succeeded")].compact)
    end
  end

  # A link that opens in a new tab, with an icon that says so.
  def new_tab_link(label, url)
    icon = tag.svg(safe_join([tag.path(d: "M14 4h6v6"), tag.path(d: "M20 4l-9 9"),
                              tag.path(d: "M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5")]),
                   width: 12, height: 12, viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
                   "stroke-width": 2, "stroke-linecap": "round", "aria-hidden": true)
    link_to(url, target: "_blank", rel: "noopener", class: "new-tab") do
      safe_join([label, icon, tag.span(" (opens in a new tab)", class: "visually-hidden")])
    end
  end

  def nav_link(label, path, count: nil, sub: false, current: false)
    link_to(path, class: ["navlink", ("sub" if sub)], "aria-current": (current ? "page" : nil)) do
      safe_join([tag.span(label), (tag.span(number_with_delimiter(count), class: "count") if count)].compact)
    end
  end

  def money(amount, unit = "USD")
    return "—" if amount.nil?

    number_to_currency(amount, unit: unit == "USD" ? "$" : "#{unit} ", precision: amount.abs < 100 ? 2 : 0)
  end

  def resource_path_for(arn)
    resource_path(Tether::Slug.for(arn))
  end

  def tag_chips(tags, limit: 3)
    chips = tags.to_h.first(limit).map { |key, value| tag.span("#{key}=#{value}", class: "chip mono") }
    more = tags.to_h.size > limit ? tag.span("+#{tags.size - limit}", class: "muted small") : nil
    safe_join([*chips, more].compact, " ")
  end

  def time_or_never(value)
    if value
      "#{time_ago_in_words(value.is_a?(String) ? Time.zone.parse(value) : value)} ago"
    else
      "never"
    end
  end
end
