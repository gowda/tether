# frozen_string_literal: true

module ApplicationHelper
  def money(amount, unit = "USD")
    return "—" if amount.nil?

    number_to_currency(amount, unit: unit == "USD" ? "$" : "#{unit} ", precision: amount.abs < 100 ? 2 : 0)
  end

  # "about 3 hours ago", with the exact time in the reader's time zone on hover.
  def local_time(time)
    title = time.utc.strftime("%-d %b %Y, %H:%M UTC")
    tag.time("#{time_ago_in_words(time)} ago", datetime: time.iso8601, title: title, data: { controller: "local-time" })
  end

  # Each validation message sits right under the field it is about.
  def field_error(record, attribute)
    messages = record&.errors&.full_messages_for(attribute)
    return if messages.blank?

    tag.span(messages.to_sentence, class: "field-error", role: "alert")
  end
end
