# frozen_string_literal: true

# GitHub's side of the Tether GitHub App. Setup: GitHub sends the browser
# back to the one address registered with the app, on the apex host, after
# an install. Webhooks: GitHub reports installs removed or suspended.
class GithubController < ActionController::Base # rubocop:disable Rails/ApplicationController
  skip_forgery_protection only: :webhook

  def setup
    project, return_to = GithubApp.install_state(params[:state])
    unless project
      return render(plain: "This install link has expired. Start again from Repositories in Tether.",
                    status: :bad_request)
    end

    github = GithubApp.new
    installation_id = params.expect(:installation_id)
    unless github.user_can_see?(installation_id, params.expect(:code))
      return render(plain: "GitHub did not confirm that you can see this installation.", status: :forbidden)
    end

    account = github.installation(installation_id).fetch("account")
    project.github_installation&.destroy!
    project.create_github_installation!(installation_id: installation_id, account_login: account["login"],
                                        account_type: account["type"])
    redirect_to project.workspace.url(return_to), allow_other_host: true
  end

  def webhook
    body = request.raw_post
    return head(:unauthorized) unless GithubApp.valid_webhook?(body, request.headers["X-Hub-Signature-256"])

    event = JSON.parse(body)
    if request.headers["X-GitHub-Event"] == "installation" && %w[deleted suspend].include?(event["action"])
      GithubInstallation.where(installation_id: event.dig("installation", "id")).destroy_all
    end
    head :no_content
  end
end
