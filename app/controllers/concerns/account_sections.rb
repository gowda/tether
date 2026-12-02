# Actions on an account page answer by morphing only the section they change,
# so the page keeps its position and errors stay next to their fields.
module AccountSections
  private

  def start_job(account, job, kind)
    current_project.sync_runs.create!(kind: kind, subject: account.slug)
    job.perform_later(account)
  end

  def job_streams(account, kind)
    run = SyncRun.latest(current_project, kind, account.slug)
    locals = { account: account, kind: kind }
    [turbo_stream.replace(helpers.dom_id(account, kind), method: :morph, partial: "accounts/job", locals: locals),
     turbo_stream.replace(helpers.dom_id(account, "#{kind}_row"), method: :morph, partial: "accounts/row_job",
                                                                  locals: locals),
     turbo_stream.replace(run.dom_id, method: :morph, partial: "sync_runs/sync_run", locals: { sync_run: run })]
  end

  def render_section(account, partial, target: partial, status: :ok, **locals)
    respond_to do |format|
      format.turbo_stream do
        locals = { account: account, **locals }
        stream = turbo_stream.replace(
          helpers.dom_id(account, target), method: :morph, partial: "accounts/#{partial}", locals: locals
        )
        render turbo_stream: stream, status: status
      end
      format.html { redirect_to account_path(account) }
    end
  end
end
