# frozen_string_literal: true

# Defined before the requires, because a class body can name it.
module Tether
  class Error < StandardError; end
end

require_relative "tether/config"
require_relative "tether/state_file"
require_relative "tether/store"
require_relative "tether/labeler"
require_relative "tether/collectors/state"
require_relative "tether/discovery"
require_relative "tether/categories"
require_relative "tether/terraform_import"
require_relative "tether/terraform_code"
require_relative "tether/slug"
require_relative "tether/catalog"
require_relative "tether/relations"
require_relative "tether/describer"
require_relative "tether/icons"
require_relative "tether/topology"
require_relative "tether/report/pieces"
require_relative "tether/report/cards"
require_relative "tether/report/tasks"
require_relative "tether/report/details"
require_relative "tether/report"
require_relative "tether/collectors/ecs_tasks"
require_relative "tether/collectors/discover"
require_relative "tether/collectors/load_balancer_chains"
require_relative "tether/collectors/resource_facts"
require_relative "tether/collectors/history"
require_relative "tether/cli"
