# Design

The principles behind Tether's product, its model of AWS resources and its
screens. New work follows them; a change to one is a change to this file first.

## Product

1. **AWS comes first and stands alone.** Most teams have no Terraform. Everything
   starts from what runs in AWS: inventory, applications, flows, cost and health
   work with AWS access only.
2. **Code is an upgrade, offered in place.** A repository is connected from the
   view that needs it, never as an onboarding step. Repositories are picked from
   the GitHub App installation, never typed.
3. **Terraform state is optional.** Tether maps code to resources from the code
   itself. A state file only confirms blocks that fit more than one resource, and
   is never asked for before a repository is connected.
4. **Ask little up front.** Each step asks only for what it needs.
5. **Tether never changes AWS.** It reads through a read-only role. Changes go
   through pull requests or commands a person runs.

## Resources

### Interpret, don't copy

A row says what a resource does for a person, not how AWS stores it. A Cloud
Map service reads as its DNS name and the ECS service behind it; a hosted zone
as its domain and record count. ARNs and IDs stay on every resource, because
links, matching and Terraform import need them, but they are not what a row
shows.

Names and casing follow AWS: the service as AWS names it ("Elastic Load
Balancing", "Amazon SQS") and the resource type as its console does ("Target
group", "Listener rule").

### Three kinds of link

Classifying thousands of resources one by one is not a task for people. Tether
links resources so that people classify a few and the rest follow.

| Link | Meaning | Example | Effect |
| --- | --- | --- | --- |
| **Owns** | The part exists only for its owner | ECS service → its task definitions, security groups, log group | The part moves with its owner |
| **Uses** | A shared dependency | ECS service → RDS database it may reach | Shown under every user, never pulled into one |
| **Connects** | Traffic between entry points | Load balancer → listener rule → target group → ECS service | Shown as the request flow |

### Entry points

An entry point owns its parts and is what people classify.

- **ECS service:** always an entry point. Web when it is a target of a load
  balancer, a worker otherwise.
- **EC2 instance:** an entry point, unless it is capacity for an ECS cluster;
  then the cluster owns it.
- **Lambda function:** an entry point, described by what invokes it: a queue or
  stream, an HTTP front, a schedule or an event.
- **Load balancer:** an entry point that connects to others. It belongs to an
  application only when all its targets do; otherwise it is shared.
- **RDS database:** stands alone and is used by whatever its security group
  admits.

A link is made only from what AWS states (a field, a policy, a naming rule AWS
itself applies). Where the owner is not clear, the resource stands alone.

## Screens

1. **Nothing jumps.** Forms and in-page actions update in place. A failed
   action shows each message under the field it is about; no redirect to a
   flash.
2. **Words for customers only.** Copy says what to do or what is true, never
   internal keys, slugs or job names. Errors say exactly what is wrong.
3. **An action explains itself in a row.** Title and description on the left,
   the button on the right; never help text trailing a button.
4. **One field per row,** each with its label. Inputs and file pickers share
   one style.
5. **Tags are pills** at the top right of a row, the ones that say where a
   resource belongs first; never a column.
6. **Collapsible groups** show a chevron at the right of the heading, never a
   marker before the name.
7. **Card grids end flush.** Cards keep their natural width as a minimum and
   are broken into lines the way TeX justifies a paragraph, so every line,
   the last included, fills the width (`app/javascript/lib/justify.js`).
8. **One button size.** Every button is `.btn` (36px, the height of an
   input); `.btn-dark` marks the main action. No smaller variant.
