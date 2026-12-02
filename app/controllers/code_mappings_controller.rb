# Confirms which resource an ambiguous block describes, in place.
class CodeMappingsController < ApplicationController
  include CodeMappingsHelper

  def update
    mapping = CodeMapping.where(project: current_project).find(params.expect(:id))
    arn = params[:arn].to_s
    errors = {}
    if mapping.candidates.include?(arn)
      mapping.confirm!(arn)
    else
      errors[mapping.id] = "Choose the resource this block describes from the list."
    end
    render_code(mapping.repository, errors)
  end

  private

  def render_code(repository, errors)
    locals = { repository: repository, errors: errors, mappings: code_mappings_for(repository, current_environment) }
    stream = turbo_stream.replace(
      helpers.dom_id(repository, :code), method: :morph, partial: "applications/code", locals: locals
    )
    render turbo_stream: stream, status: errors.empty? ? :ok : :unprocessable_content
  end
end
