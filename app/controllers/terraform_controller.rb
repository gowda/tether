# frozen_string_literal: true

# Import blocks that bring selected resources under a repository. Tether
# writes text for a pull request; it never changes AWS.
class TerraformController < ApplicationController
  def new
    arns = Array(params[:arns]).compact_blank
    return redirect_to(uncategorized_path, alert: "Select resources first.") if arns.empty?

    @items = project_context.items.select { |item| arns.include?(item.arn) }
    @repositories = current_project.repositories.order(:name)
    @repository = @repositories.find_by(name: params[:repository]) || @repositories.first
    @generator = generator
  end

  private

  def generator
    ImportFiles.new(@items, name: params[:file].presence || "imported",
                            folder: params[:folder].presence || @repository&.terraform_dir)
  end
end
