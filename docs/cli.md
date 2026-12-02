# Tether command-line tool

Tether ties every AWS resource to the Terraform code and the commits behind it.
It is for the people who run AWS accounts with Terraform and want to see only
what they own, who changed it, and what nobody owns yet.

```console
$ bin/tether owner arn:aws:sqs:us-east-1:111111111111:shop-orders
shop  develop  aws_sqs_queue.orders
  aws:      arn:aws:sqs:us-east-1:111111111111:shop-orders
  state:    shop.tfstate (develop account)
  created:  3f9c2a1e 2026-01-05 Ada: Add orders queue
  modified: 8b21d04f 2026-03-15 Ada: Keep orders for four days
```

## Why

The AWS console shows every service, whether you use it or not, and it lists
the network interfaces and log groups that AWS creates for your functions next
to the resources you made. It knows nothing of Terraform. Without Tether, you
find the code for a queue by searching tags and repositories, and you find who
changed it by reading `git log` by hand. With Tether, the queue sits under its
repository, with the commit that created it and the commit that last changed it.

## Quick start

1. Install the gems, then copy the example configuration and fill in your
   accounts and repository checkouts.

   ```console
   bundle install
   cp tether.example.yml tether.yml
   ```

2. Load a state file and the history of its repository.

   ```console
   bin/tether load_state shop.tfstate --account develop
   bin/tether collect history --repository shop
   ```

3. List the resources of the account, and the running tasks of its ECS
   clusters. This step reads AWS with the profile in `tether.yml` and prints
   its progress. The profile needs `resource-explorer-2:ListResources`,
   `ecs:ListTasks` and `ecs:DescribeTasks`.

   ```console
   bin/tether discover --account develop
   bin/tether load_discovery discovery-develop.json
   ```

4. Write the view and open it.

   ```console
   bin/tether report
   open tether.html
   ```

   You see a tab for `shop`, then **Uncategorized** for the resources that no
   state file owns. A repository tab follows a request from left to right
   in cards: load balancers with their listener rules, the target groups the
   rules forward to, and the ECS services with their task definitions, roles,
   logs and security groups inside them. Events, messaging and monitoring
   follow as rows of cards. Each card opens a details page with identifiers,
   history, tags and its neighbours; its Code button shows the resource block
   on the release branch, linked on GitHub, as `bin/tether collect history`
   last read it.

## Use

- `bin/tether owner <arn>` shows the Terraform address that owns an ARN.
- `bin/tether timeline <address> --repository <name> --environment <name>`
  lists every commit that touched the resource block, newest first.
- `bin/tether console` prints the tabs of the view in the terminal.
- `bin/tether generate --category Uncategorized` prints Terraform import blocks.
  Put them in the repository that should own the resources, then run
  `terraform plan -generate-config-out=generated.tf` to write the resource
  blocks.
- `bin/tether collect state` reads every state file from the state buckets.

The view is read-only. Its **Terraform for selected** and **Categorize
selected** buttons only prepare text for a pull request.

## Configuration

`tether.yml` names each AWS account with its CLI profile and state bucket, and
the checkout of each Terraform repository with the branch of each environment.
[`tether.example.yml`](../tether.example.yml) shows each setting.

`categories.yml` holds manual categories. A rule matches tags, an ARN glob or a
resource type. Terraform state always wins over a rule. Change the file through
a pull request.

## How it works

Tether keeps one SQLite file, the index. A state file gives one row per
resource instance, with its address and its AWS id. `collect history` finds
each `resource` block in the repository, following local modules, and runs
`git log -L` on its lines. A discovery file lists every resource of an account;
[discovery-contract.md](discovery-contract.md) describes its format.
The view joins the three on the ARN, or on the id that ends the ARN.

## Limits

- Tether reads AWS. It never changes it.
- History follows local modules only, and a `moved` block starts a new history.
- `discover` needs Resource Explorer, with an index in each region you use.
- Import blocks cover about 25 resource types. The view marks the rest.

## Development

```console
bundle exec rspec
bundle exec rubocop
```

The specs use fixtures and stubbed AWS clients, so they need no credentials.

## Icons

The view uses AWS Architecture Icons. See `lib/tether/icons/NOTICE.md`.
