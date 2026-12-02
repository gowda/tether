# Drift runner

Drift detection compares the Terraform code of a repository with the live
AWS resources through a refresh-only `terraform plan`. It is off. This
document records why, and what must exist before it can be turned on.

## Why it is off

- A refresh-only plan still installs the providers of the configuration and
  evaluates its data sources.
- The providers come from the lock file of the repository. The `external`
  data source runs any program that the configuration names.
- In the worker of the app, that code runs with the environment, the
  filesystem and the network of the worker. It can reach the database, the
  secrets of the app and the data of every workspace.
- `config.x.drift_detection` is false in every environment. `DriftJob`
  returns before Terraform runs, and the Drift page says that drift
  detection is not available yet.

## The runner

Each drift run executes in its own environment, which holds only the inputs
of that run.

- Terraform installs providers only from a local mirror of approved
  providers. A configuration that needs another provider fails at `init`,
  before any provider code runs.
- Each run is one AWS Fargate task, so each run has its own virtual machine.
- The task has no database URL and no secret of the app.
- The task role may only assume roles named `TetherReadOnly`. The task
  assumes the role of one account with the external ID of that account. The
  external ID stops a run from reaching another account.
- The security group allows outbound HTTPS only. The task cannot reach the
  app or the database.
- The task reads the repository with a GitHub token for that one repository.
- The task writes the plan JSON to a pre-signed S3 URL for that run, then
  exits. Its filesystem ends with it.
- A time limit ends a run that hangs.

## Orchestration

AWS Step Functions owns the orchestration. The app does not.

- The app makes one `StartExecution` call for each run. The input holds the
  run ID, the account, the repository, the state location and the result
  URL. It holds no credentials. It holds the external ID, which the
  execution history keeps.
- The state machine starts the task with the ECS `RunTask` integration that
  waits for the task. It owns the time limit, the retries and the cleanup.
- When the execution ends, an EventBridge rule calls an internal endpoint of
  the app through an API destination, with the run ID and the outcome. A
  shared secret signs the call.
- The endpoint enqueues a job that loads the plan JSON from S3 and marks the
  run as done or failed.
- The app never polls ECS and never waits for a task.

## Local development

A local runner starts the same image with `docker run`. It calls the same
endpoint when the run ends.

## Where each part lives

- This repository holds the `StartExecution` call, the callback endpoint,
  the load job and the local runner.
- The private deployment repository holds the state machine, the task
  definition, the task role, the security group, the result bucket, the
  EventBridge rule, the API destination and the signing secret.

## Open points

- Restricting outbound traffic by domain name, for example with AWS Network
  Firewall.
- The list of approved providers.
