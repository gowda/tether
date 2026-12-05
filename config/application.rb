# frozen_string_literal: true

require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "action_cable/engine"

Bundler.require(*Rails.groups)

# The Tether library in lib/tether: state, discovery, history, topology.
require_relative "../lib/tether"

module Tether
  class Application < Rails::Application
    # Local and test pages use the dev brand so they are distinct from the live site.
    config.x.drift_detection = false
    config.x.brand = { lockup: "tether-lockup-dev.svg", icon_prefix: "/dev" }

    config.load_defaults 8.1

    # lib/tether is a plain Ruby library, loaded above.
    config.autoload_lib(ignore: %w[assets tasks tether])

    config.generators.system_tests = nil
    config.generators.test_framework :rspec

    config.active_job.queue_adapter = :solid_queue
    config.solid_queue.connects_to = { database: { writing: :queue } }

    # Workspace domains whose Google accounts may try to sign in. The
    # allowed_users table decides who gets in.
  end
end
