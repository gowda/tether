# frozen_string_literal: true

# Business capabilities, each a set of applications and categories.
class CapabilitiesController < ApplicationController
  def create
    capability = current_project.capabilities.new(capability_params)
    if capability.save
      redirect_to cost_path
    else
      redirect_to cost_path, alert: capability.errors.full_messages.to_sentence
    end
  end

  def update
    capability = current_project.capabilities.find(params.expect(:id))
    capability.update!(capability_params)
    redirect_to cost_path
  end

  def destroy
    capability = current_project.capabilities.find(params.expect(:id))
    capability.destroy!
    redirect_to cost_path
  end

  private

  def capability_params
    permitted = params.expect(capability: [:name, { categories: [] }])
    permitted[:categories] = Array(permitted[:categories]).compact_blank
    permitted
  end
end
