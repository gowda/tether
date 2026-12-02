module CodeMappingsHelper
  def mapping_level_label(mapping)
    case mapping.level
    when "confirmed" then mapping.confirmed_by_state? ? "Confirmed by state" : "Confirmed by you"
    when "matched" then "Matched by name"
    else "More than one fits"
    end
  end

  # The blocks of a repository in the environment on screen, the ones that
  # need a choice first.
  def code_mappings_for(repository, environment)
    repository.code_mappings.where(environment: [environment.to_s, ""])
              .in_order_of(:level, %w[ambiguous matched confirmed]).order(:path, :first_line)
  end
end
