# frozen_string_literal: true

# GitHub's side of the Tether GitHub App. Setup: GitHub sends the browser
# back to the one address registered with the app, on the apex host, after
# an install. Webhooks: GitHub reports installs removed or suspended.
class GithubController < ActionController::Base # rubocop:disable Rails/ApplicationController
  skip_forgery_protection only: :webhook

  def setup
    project, return_to, authorized_installation, grant_id = GithubApp.install_state(params[:state])
    unless project
      return render(plain: "This install link has expired. Start again from Repositories in Tether.",
                    status: :bad_request)
    end

    installation_id = authorized_installation || params.expect(:installation_id)
    unless attach_installation?(project, installation_id, grant_id)
      return render(plain: "GitHub did not confirm that you can see this installation.", status: :forbidden)
    end

    redirect_to project.workspace.url(return_to), allow_other_host: true
  rescue GithubGrant::StaleAuthorization => e
    render plain: e.message, status: :conflict
  rescue ActiveRecord::RecordNotUnique
    installation_conflict
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record.errors.of_kind?(:installation_id, :taken)

    installation_conflict
  end

  def webhook
    body = request.raw_post
    return head(:unauthorized) unless GithubApp.valid_webhook?(body, request.headers["X-Hub-Signature-256"])

    event = JSON.parse(body)
    revoke_installation(request.headers["X-GitHub-Event"], event)
    head :no_content
  end

  private

  def revoke_installation(type, event)
    installation_id = event.dig("installation", "id")
    if type == "installation" && %w[deleted suspend].include?(event["action"])
      GithubGrant.revoke(installation_id)
    elsif type == "installation_repositories" && event["action"] == "removed"
      ids = Array(event["repositories_removed"]).map { |repository| repository.fetch("id") }
      GithubGrant.revoke(installation_id, repository_ids: ids)
    end
  end

  def attach_installation?(project, installation_id, grant_id)
    grant = GithubGrant.new(project)
    timestamp = grant.reauthorization_timestamp(grant_id) if grant_id
    github = GithubApp.new
    token = github.user_token(params.expect(:code))
    return false unless github.user_can_see?(installation_id, token)

    account = github.installation(installation_id).fetch("account")
    repository_ids = github.user_repository_ids(installation_id, token)
    grant.replace!(
      expected_grant_id: grant_id, expected_grant_updated_at: timestamp,
      installation_id: installation_id, account_login: account["login"],
      account_type: account["type"], repository_ids: repository_ids
    )
    true
  end

  def installation_conflict
    render plain: "This GitHub installation is already connected to another project.", status: :conflict
  end
end
