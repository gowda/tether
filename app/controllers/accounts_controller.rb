# frozen_string_literal: true

# AWS accounts of the current project, and onboarding: the role to create,
# the access check, discovery.
class AccountsController < ApplicationController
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

  def update
    @saved = SourceLock.synchronize(current_project.id) { @account.update(account_params) }
    respond_to do |format|
      format.turbo_stream { render :update, status: @saved ? :ok : :unprocessable_content }
      format.html { redirect_to account_path(@account) }
    end
  end

  def destroy
    SourceDisconnect.new(@account).call
    redirect_to accounts_path, notice: "#{@account.name} removed from Tether. Nothing changed in AWS."
  end

  def check
    AccessCheckJob.perform_later(@account)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to account_path(@account) }
    end
  end

  def discover
    DiscoveryJob.perform_later(@account)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to account_path(@account) }
    end
  end

  def cloudformation
    template = RoleSetup.new(@account).cloudformation
    return redirect_to(account_path(@account), alert: RoleSetup::MISSING_PRINCIPAL) unless template

    send_data template, filename: "tether-read-only-#{@account.slug}.yml",
                        type: "text/yaml", disposition: "attachment"
  end

  private

  def set_account
    @account = current_project.aws_accounts.find(params.expect(:id))
  end

  def account_params
    params.expect(aws_account: %i[name account_id region role_arn resource_explorer_view_arn])
  end
end
