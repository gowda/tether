# Tether

Tether shows what runs in your AWS accounts, grouped by the application that owns it, next to the Terraform code behind each resource.
It is for teams that run AWS with Terraform and want each resource tied to its code and its commits.

This is the application `shop` in Tether, with invented data:

| Resource | Terraform code | Last changed by |
| --- | --- | --- |
| `shop-web` load balancer | `infra/web.tf`, `aws_lb.web` | `3f2a91c` Add HTTPS listener |
| `shop-web` ECS service | `infra/ecs.tf`, `aws_ecs_service.web` | `b71e04d` Raise task count to 4 |
| `shop-orders` SQS queue | `infra/queues.tf`, `aws_sqs_queue.orders` | `9c0d5e2` Set visibility timeout to 60s |

## Why

The AWS console lists every resource by type and knows nothing of Terraform.
Say an alarm fires on the queue `shop-orders`. Without Tether, you read its tags, guess the repository, and search the code for the queue name.
With Tether, you open the queue and see its repository, its file and lines, and the commit that last changed it.
Tether also lists the resources that no repository owns, so you can bring them under code.

## Quick start

You need Ruby 3.4, Node 26 with Yarn 1, and PostgreSQL.

1. Install the dependencies and prepare the database.

   ```bash
   bundle install
   yarn install
   bin/rails db:prepare
   ```

2. Copy the example environment. It turns on the development sign-in.

   ```bash
   cp .env.example .env
   ```

3. Start the app.

   ```bash
   bin/dev
   ```

4. Open http://localhost:3000 and click **Create a workspace**.

5. Fill in the name `Acme` and the owner email `you@acme.example`, then click **Create workspace**.
   The address becomes `acme`, the company part of the email.

6. On http://acme.localhost:3000, click **Development sign-in as the owner**.
   You see the overview of the workspace Acme.

Without the development sign-in, **Create a workspace** asks for the name and a Google Workspace sign-in.
The owner email and the sign-in domain come from that account, and you choose the address last.

## Use

- **Applications** shows one view for each Terraform repository.
  A request flows from load balancer to target group, to the ECS service and its tasks.
- **Uncategorized** lists the resources that no repository tracks.
  **Generate Terraform** writes import blocks for them.
- **Hidden** lists the resources that AWS creates for you, grouped by reason.
- **Cost** and **Health** show spend by tag and alarms. **Drift** is off until the isolated runner in
  [docs/drift-runner.md](docs/drift-runner.md) exists.

Tether never changes AWS.

To load an index that the command-line tool wrote, add its accounts and repositories first. Name each account so that its key matches the index, such as `develop`.
The import goes into the project `Default`, which Tether creates on your first visit, unless you set `PROJECT`.

```bash
WORKSPACE=acme FILE=path/to/tether.db bin/rails tether:import_index
```

[docs/cli.md](docs/cli.md) documents the command-line tool in `bin/tether`.
[docs/design.md](docs/design.md) holds the design principles: the product, the resource model and the screens.
[docs/faq.md](docs/faq.md) answers common setup problems, such as a failing access check.

## Configuration

| Variable | Purpose |
| --- | --- |
| `TETHER_HOST` | Apex host. Each workspace uses `<slug>.<host>`. |
| `TETHER_DATABASE_HOST`, `TETHER_DATABASE_PORT`, `TETHER_DATABASE_USERNAME`, `TETHER_DATABASE_PASSWORD` | PostgreSQL connection. |
| `TETHER_QUEUE_DATABASE_HOST` | Optional separate host for the Solid Queue database. |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | Google sign-in. |
| `TETHER_TRUSTED_PRINCIPAL` | The role that each `TetherReadOnly` role trusts. |
| `TETHER_CFN_TEMPLATE_URL` | Public URL of `config/cloudformation/tether-read-only.yml`. |
| `GITHUB_APP_ID`, `GITHUB_APP_SLUG`, `GITHUB_APP_PRIVATE_KEY` | Optional. The GitHub App that each workspace installs to connect repositories. |
| `GITHUB_APP_CLIENT_ID`, `GITHUB_APP_CLIENT_SECRET` | The app's OAuth client. Confirms that the person installing can see the installation. |
| `GITHUB_WEBHOOK_SECRET` | Verifies webhooks sent to `/github/webhooks`. |

The GitHub App needs read access to repository contents and metadata.
Set its setup URL to `https://<TETHER_HOST>/github/setup` and check "Request user authorization (OAuth) during installation".
Register the same apex-host URL as a callback URL for GitHub reauthorization.
Set its webhook URL to `https://<TETHER_HOST>/github/webhooks`.

## How it works

Each workspace connects AWS accounts through a `TetherReadOnly` role, created from the CloudFormation template.
The role trusts only the Tether task role, and requires an external ID unique to that account.
Tether reads state files, Resource Explorer and repository history, then joins them on the ARN.
Background jobs run on Solid Queue, in the same PostgreSQL server by default.

Each release publishes a Docker image for amd64 and arm64.

```bash
docker pull ghcr.io/gowda/tether:0.1.0
```

The image runs the web server on port 3000.
Run `./bin/jobs` as the command for the jobs service.

## Limits

- History follows local modules only, and a `moved` block starts a new history.
- Discovery needs Resource Explorer, with an index in each region you use.
- Import blocks cover about 25 resource types. The view marks the rest.
- Sign-in supports Google Workspace only.

## Development

These commands run the tests, lint and full security scans locally.

```bash
bundle exec rspec
bundle exec rubocop
bin/brakeman --no-pager
bin/bundler-audit check --update
docker run --rm -v "$PWD:/src" -w /src ghcr.io/google/osv-scanner:v2.7.1 scan source --lockfile=yarn.lock
docker run --rm -v "$PWD:/src" -w /src semgrep/semgrep:1.187.0 semgrep scan --config p/javascript --metrics=off --error .
```

The specs use fixtures and stubbed AWS clients, so they need no credentials.
[AGENTS.md](AGENTS.md) holds the rules for a change.
To release, push a tag such as `v0.1.0`. The release workflow builds and publishes the image.

## Security

Tether holds no static AWS credentials.
It assumes the read-only role in each account with that account's external ID.
Report a vulnerability through a private GitHub security advisory on this repository.

## License

MIT. See [LICENSE](LICENSE).
The view uses AWS Architecture Icons; see `lib/tether/icons/NOTICE.md`.
