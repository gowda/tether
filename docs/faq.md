# Frequently asked questions

## Check access fails with "not authorized to perform: sts:AssumeRole" after the account was added again

```
User: arn:aws:sts::222222222222:assumed-role/TetherReadOnlyLocal/default_session is not authorized to perform:
sts:AssumeRole on resource: arn:aws:iam::111111111111:role/TetherReadOnly
```

Tether gives every account a new external ID when the account is added.
If an account was removed and added again, or the database was reset, Tether now sends a new ID.
The `TetherReadOnly` role in AWS still requires the old one, so AWS refuses.

To confirm, compare the ID that the role requires with the one on the account page:

```bash
aws iam get-role --role-name TetherReadOnly --query Role.AssumeRolePolicyDocument
```

If `sts:ExternalId` differs from the account page, recreate the role from a fresh template:

1. Download the template again from the account page (CloudFormation tab).
2. Delete the Tether stack in the account.
3. Create the stack again from the new template.
4. Check access.

Updating the existing stack with the new template did not replace the external ID in practice; deleting and creating the stack did.
With the Terraform setup instead, apply the snippet from the account page again.

The `/default_session` part of the caller is the session name of the assumed role.
A trust policy that names the role ARN matches every session of that role, so the suffix is not the cause.
