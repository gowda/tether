# AWS accounts of the current project, and onboarding: the role to create,
# the access check, discovery.
class AccountsController < ApplicationController
  include AccountSections

  before_action :set_account, except: %i[index new create]

  def index
    @accounts = current_project.aws_accounts.order(:name)
  end

  def show
    @role_setup = RoleSetup.new(@account)
  end

  def new
    @account = current_project.aws_accounts.new(region: "us-east-1")
  end

  def edit; end

  def create
    @account = current_project.aws_accounts.new(account_params)
    if @account.save
      redirect_to account_path(@account)
    else
      render :new, status: :unprocessable_content
    end
  end

  # Saving stays where it was made: the edit form, or the role step of the
  # account page, morphs in place with each message under its field.
  def update
    saved = @account.update(account_params)
    status = saved ? :ok : :unprocessable_content
    if params[:section] == "access_step"
      render_section(@account, :access_step, status: status)
    else
      render_section(@account, :form, target: :form, saved: saved, status: status)
    end
  end

  def destroy
    @account.destroy!
    redirect_to accounts_path, notice: "#{@account.name} removed from Tether. Nothing changed in AWS."
  end

  def check
    start(AccessCheckJob, "access")
  end

  def discover
    start(DiscoveryJob, "discovery")
  end

  def cloudformation
    send_data RoleSetup.new(@account).cloudformation, filename: "tether-read-only-#{@account.slug}.yml",
                                                      type: "text/yaml", disposition: "attachment"
  end

  private

  # Records the run as queued so the button shows it at once, then answers
  # by replacing only what shows that job: its box on the account page, or
  # its button and status in the accounts table. Missing targets are skipped.
  def start(job, kind)
    start_job(@account, job, kind)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: job_streams(@account, kind) }
      format.html { redirect_to account_path(@account) }
    end
  end

  def set_account
    @account = current_project.aws_accounts.find(params.expect(:id))
  end

  def account_params
    params.expect(aws_account: %i[name account_id region role_arn resource_explorer_view_arn])
  end
end
