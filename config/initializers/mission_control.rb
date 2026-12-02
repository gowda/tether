# frozen_string_literal: true

# The jobs dashboard sits behind Tether's own sign-in.
Rails.application.config.mission_control.jobs.base_controller_class = "ApplicationController"
Rails.application.config.mission_control.jobs.http_basic_auth_enabled = false
