# modules/iam

One IAM role + instance profile, shared by every EC2 instance in the
environment (bastion, LB, masters, workers), granting SSM Session Manager
access.

## What gets created

- `data "aws_iam_policy_document" "ec2_assume_role"` — the *trust policy*:
  who is allowed to assume this role.
- `aws_iam_role` — the role itself, empty of permissions until you attach
  policies to it.
- `aws_iam_role_policy_attachment` — attaches AWS's managed
  `AmazonSSMManagedInstanceCore` policy, which is what actually grants
  permissions (start an SSM session, send commands, etc).
- `aws_iam_instance_profile` — the wrapper that lets you actually attach a
  role to an EC2 instance.

## Study questions

**Q: What's the difference between a role's *trust policy* and the policies
attached to it?**
A: The trust policy (`assume_role_policy`, built from the
`aws_iam_policy_document` data source here) answers "who can assume this
role" — in this case, only the EC2 service itself. The attached policy
(`AmazonSSMManagedInstanceCore`) answers "what can you do once you've
assumed it." Getting these two concepts confused is one of the most common
IAM debugging traps — a missing trust statement produces `AccessDenied` on
the *assume-role* step, before your attached permissions are even
evaluated.

**Q: Why can't you just attach an `aws_iam_role` straight to an
`aws_instance`?**
A: EC2 predates the general IAM role model's current form and only knows how
to accept an *instance profile* — historically a role could hold multiple
profiles (that restriction is gone now, but the API shape stuck). Terraform
still requires you create both: the role for permissions, the profile as the
thing actually referenced by `aws_instance.iam_instance_profile`.

**Q: Why give every instance SSM access instead of relying only on the
bastion + SSH keys?**
A: Two independent paths to reach an instance instead of one. If the bastion
is down, misconfigured, or its security group gets locked out, SSM Session
Manager (driven by IAM, not network reachability) still gets you a shell —
and it doesn't require opening port 22 anywhere. In this setup SSH via the
bastion is still available for normal admin work; SSM is the fallback plus
the way to avoid distributing SSH keys to every engineer.

**Q: Why is this a single shared role instead of a separate role per
instance group (bastion role, master role, worker role, ...)?**
A: All four instance groups need exactly the same permission today (SSM
access, nothing else). Separate roles would be duplicate resources with
identical policy documents — pure overhead. If masters later need
AWS-specific permissions (e.g. an in-tree cloud provider integration, or
IAM Roles for Service Accounts), that's the point to split a `masters`-only
role out of this module rather than widening the shared one.
