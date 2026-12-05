# frozen_string_literal: true

# One resource: what it is, the code that made it and every commit since,
# its tags and the resources on either side of it.
class DetailsController < ApplicationController
  def show
    @item = project_context.find_item_by_slug(params[:slug].to_s)
    raise ActiveRecord::RecordNotFound, "no resource #{params[:slug]}" unless @item

    @rows = environment_rows(@item.state)
    @node = topology_node(@rows.first)
    @signals = HealthSignal.where(project: current_project, arn: @item.arn)
    @mappings = code_mappings(@item.arn)
  end

  private

  def code_mappings(arn)
    CodeMapping.where(project: current_project).includes(:repository)
               .where("? = ANY(arns) OR (level = 'ambiguous' AND ? = ANY(candidates))", arn, arn)
  end

  # The state rows of the chosen environment, or all of them when it has none.
  def environment_rows(rows)
    chosen = rows.select { |row| current_environment.nil? || row["environment"] == current_environment }
    chosen.empty? ? rows : chosen
  end

  def topology_node(row)
    return unless row

    @topology = project_context.topology(row["repository"], row["environment"])
    @topology.nodes.find { |node| node.rows.any? { |r| r["address"] == row["address"] } }
  end
end
