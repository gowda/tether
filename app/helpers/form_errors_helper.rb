# Each validation message sits right under the field it is about.
module FormErrorsHelper
  def field_error(record, attribute)
    messages = record&.errors&.full_messages_for(attribute)
    return if messages.blank?

    tag.span(messages.to_sentence, class: "field-error", role: "alert")
  end
end
