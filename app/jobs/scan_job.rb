# frozen_string_literal: true

# A full scan of a project: discovery for each account, then the state and
# code of each repository. A failed step is recorded on its run and
# the scan goes on.
class ScanJob < ApplicationJob
  def perform(project, run_ids)
    ScanCollection.new.run(project, run_ids)
  end
end
