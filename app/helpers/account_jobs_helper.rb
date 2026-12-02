# The words of the job buttons on an account page, and their routes.
module AccountJobsHelper
  ACCOUNT_JOBS = {
    "access" => { button: "Check access", busy: "Checking access", done: "Checked", never: "Not checked yet",
                  route: :check_account_path, style: "btn-dark" },
    "discovery" => { button: "Discover now", busy: "Discovering", done: "Discovered", never: "Not discovered yet",
                     route: :discover_account_path, style: "btn-dark" }
  }.freeze

  def account_job_status(job, run)
    return job[:never] unless run
    return if run.running?

    ago = "#{time_ago_in_words(run.finished_at || run.updated_at)} ago"
    run.status == "failed" ? "Failed #{ago}" : "#{job[:done]} #{ago}"
  end
end
