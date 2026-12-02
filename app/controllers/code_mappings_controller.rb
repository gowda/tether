# Confirms which resource an ambiguous block describes, in place.
class CodeMappingsController < ApplicationController
  include CodeMappingsHelper

  def update
    mapping = CodeMapping.where(project: current_project).find(params.expect(:id))
    arn = params[:arn].to_s
    @errors = {}
    if mapping.candidates.include?(arn)
      mapping.confirm!(arn)
    else
      @errors[mapping.id] = "Choose the resource this block describes from the list."
    end
    @repository = mapping.repository
    @mappings = code_mappings_for(@repository, current_environment)
    render :update, formats: [:turbo_stream], status: @errors.empty? ? :ok : :unprocessable_content
  end
end
