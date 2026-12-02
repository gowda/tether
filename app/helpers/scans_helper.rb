# The scan buttons: one in the accounts table's header, the main action on
# the overview. Each shows "Scanning" while any run of the scan is going.
module ScansHelper
  SCAN_BUTTONS = {
    "scan_all" => { label: "Scan all", style: "btn" },
    "scan_now" => { label: "Scan now", style: "btn btn-dark" }
  }.freeze

  def self.scanning?(project)
    SyncRun.exists?(project: project, kind: ScansController::KINDS, status: %w[queued running])
  end
end
