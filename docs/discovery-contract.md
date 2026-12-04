# Discovery contract

This file describes the discovery file: the list of every resource in one AWS
account that Tether loads with `bin/tether load_discovery`. It is for anyone
who writes a tool that feeds Tether. `bin/tether discover` writes this format
from AWS Resource Explorer and ECS, and any other source that writes it works too.

## Format

A discovery file is one JSON document per account.

```json
{
  "contract": "tether.discovery/v1",
  "account_id": "111111111111",
  "collected_at": "2026-12-01T06:00:00Z",
  "source": "resource-explorer-2",
  "resources": [
    {
      "arn": "arn:aws:sqs:us-east-1:111111111111:shop-orders",
      "service": "sqs",
      "resource_type": "sqs:queue",
      "region": "us-east-1",
      "tags": { "app": "shop" }
    }
  ]
}
```

| Field | Required | Meaning |
| --- | --- | --- |
| `contract` | yes | Always `tether.discovery/v1`. Tether refuses any other value. |
| `account_id` | yes | The 12-digit account id. It must match an account in `tether.yml`. |
| `collected_at` | yes | When the list was taken, in ISO 8601 UTC. |
| `source` | no | The tool that wrote the file. |
| `resources[].arn` | yes | The ARN of the resource. Tether joins on it. |
| `resources[].service` | yes | The AWS service, as in the ARN: `sqs`, `ec2`, `elasticloadbalancing`. |
| `resources[].resource_type` | yes | `<service>:<type>`, as Resource Explorer names it: `sqs:queue`, `ec2:security-group`. |
| `resources[].region` | yes | The region, or `global` for a global resource. |
| `resources[].tags` | no | The tags as a JSON object. A missing value means no tags. |
| `resources[].details` | no | Facts that only some types carry, as a JSON object. See below. |

## Running ECS tasks

Resource Explorer does not list ECS tasks, so `bin/tether discover` asks ECS
for the running tasks of every cluster it finds (`ecs:ListTasks` and
`ecs:DescribeTasks`). Each task is a resource with `resource_type`
`ecs:task` and these `details`:

```json
{
  "cluster_arn": "arn:aws:ecs:us-east-1:111111111111:cluster/main",
  "group": "service:shop-web",
  "task_definition_arn": "arn:aws:ecs:us-east-1:111111111111:task-definition/shop-web:3",
  "last_status": "RUNNING",
  "health_status": "HEALTHY",
  "started_at": "2026-12-01T05:10:00Z",
  "availability_zone": "us-east-1a",
  "launch_type": "FARGATE",
  "cpu": "256",
  "memory": "512",
  "private_ip": "10.0.1.23"
}
```

`group` names the service that started the task, as `service:<name>`. The
view puts each task on that service's card. A task is a snapshot from the
moment of discovery: tasks come and go with deployments and scaling.

On the `ecs:cluster` row, set `details.tasks_listed` to true only when the
file contains every running task of the cluster. With this field set, a
service without tasks shows 0. Without it, the view leaves the count blank
because the count is unknown.

## Load balancer target groups

A load balancer can carry `details.target_group_services`, a JSON object
that maps each target group ARN to a list of ECS service ARNs. Use an empty
list for a target group with no ECS services. Tether uses these lists to
draw each service under the target group that sends it traffic.

## Rules

- A file lists one account. Load one file per account.
- A load replaces every resource of that account. A resource missing from the
  file is gone from the view.
- The `resource_type` values decide what the view hides and which import
  blocks it can write, so use the Resource Explorer names.
