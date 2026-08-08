# bootstrap

Creates the account-level, one-time resources everything else depends on:
the S3 bucket that `environments/prod` and `environments/qc` use as their
remote state backend, plus the GitHub Actions OIDC provider and the two
per-environment IAM deploy roles the CI workflow assumes. This is the only
config in the repo that uses **local** state — everything it creates is, by
definition, needed *before* a remote backend can exist.

## Run this once (from your own machine, with your own AWS credentials)

```
cd bootstrap
terraform init
terraform plan
terraform apply
```

After this, both environments' `backend.tf` already reference the bucket
name this creates (`dp-playground-tfstate-<your-account-id>`) — you don't
need to copy an output anywhere manually, but you can sanity-check it with
`terraform output bucket_name`.

Re-running `bootstrap` later (e.g. `terraform plan`) should show no changes
if nothing here was edited — that's expected, it's a "run once and forget"
config, not something applied on every deploy.

## Setting up GitHub Actions to run `terraform apply` (OIDC)

After `terraform apply` succeeds here, wire up the CI workflow
(`.github/workflows/terraform.yml`) so it can authenticate to AWS without
ever storing an AWS access key as a GitHub secret:

**1. Get the role ARNs this config just created:**
```
terraform output deploy_role_arns
```
This prints a map like `{ "prod" = "arn:aws:iam::...:role/github-actions-prod-deploy", "qc" = "arn:aws:iam::...:role/github-actions-qc-deploy" }`.

**2. Create two GitHub Environments** (repo Settings → Environments →
New environment): one named exactly `prod`, one named exactly `qc`. The
names have to match `var.deploy_environments` in `bootstrap/variables.tf`
— they're baked into the OIDC trust condition in `oidc.tf`.

**3. On the `prod` Environment, add a required-reviewers protection rule**
(yourself). This is what turns `apply` on `prod` into a manual-approval
step even though the workflow triggers automatically on push to `master`
— the job pauses and waits for you to click Approve before it can even
request AWS credentials.

**4. For each Environment, add:**
   - An Environment **variable** named `AWS_DEPLOY_ROLE_ARN` — value is
     that environment's role ARN from step 1 (`prod`'s environment gets
     the `prod` role ARN, `qc`'s gets the `qc` role ARN).
   - An Environment **secret** named `DB_PASSWORD` — the RDS master
     password for that environment (same value you'd otherwise export as
     `TF_VAR_db_password` locally).

**5. Push to `master`, or trigger manually** via Actions → Terraform →
Run workflow (lets you pick a single environment instead of both).

Nothing here stores a static AWS key anywhere — `configure-aws-credentials`
in the workflow exchanges GitHub's short-lived OIDC token for temporary AWS
credentials scoped to exactly one environment's role, valid only for that
job run.

## Study questions

**Q: Why can't `environments/prod`'s `backend.tf` just create its own S3
bucket the normal way, like every other resource?**
A: Chicken-and-egg: Terraform needs the backend to already exist *before* it
can initialize and start tracking state in it. You can't have a resource
block in `environments/prod/main.tf` that creates the very bucket its own
`backend.tf` is configured to write state into — `terraform init` would have
nowhere to put the state for that bucket resource. A separate bootstrap step
with local state breaks the cycle.

**Q: Why does the bucket name include the AWS account ID?**
A: S3 bucket names are globally unique across *all* AWS accounts, not just
yours. Baking in the account ID (via the `aws_caller_identity` data source,
not hardcoded) guarantees the name won't collide with some unrelated
bucket in another AWS customer's account, without you having to invent a
random suffix and remember to check it's actually still available.

**Q: What does `lifecycle { prevent_destroy = true }` actually protect
against?**
A: Not against `terraform destroy` in *this* config being wrong on purpose
— it protects against it being run wrong *by mistake*. If someone runs
`terraform destroy` in `bootstrap/` (maybe confusing it for an environment
directory), Terraform refuses and errors out instead of deleting the bucket
that every environment's state lives in — which would orphan `prod` and
`qc`'s remote state and very likely corrupt their ability to `plan`/`apply`
at all.

**Q: Why versioning + encryption on a bucket that's not "an application",
just state storage?**
A: The state file is the most sensitive artifact in the whole repo — it
contains the RDS password in plaintext (Terraform state does not encrypt
sensitive variable values, `sensitive = true` only hides them from CLI
output) plus every resource ID/IP in your infrastructure. Versioning means
an `apply` that somehow corrupts state can be rolled back to the previous
object version instead of losing your entire infrastructure's tracked
state. Encryption-at-rest is a baseline protection for that same sensitive
content sitting in S3.

## Study questions — GitHub OIDC (`oidc.tf`)

**Q: What problem does OIDC federation actually solve, compared to
storing an AWS access key as a GitHub secret?**
A: A GitHub secret holding a static AWS access key is a long-lived
credential — it works forever (until manually rotated) regardless of
whether a workflow run is currently happening, so if it ever leaks (log
line, compromised dependency, malicious PR from a fork) it's valid for an
attacker indefinitely. OIDC federation means GitHub mints a short-lived,
cryptographically signed token *per job run*, AWS verifies that signature
against GitHub's public OIDC provider, and hands back temporary credentials
(capped at `max_session_duration = 3600` here) that expire on their own —
there is no long-lived secret to leak in the first place.

**Q: Why two IAM roles instead of one shared GitHub Actions role for both
environments?**
A: Same blast-radius reasoning as everywhere else in this repo. If `qc`
and `prod` shared one CI role, any bug in the `qc` deploy (or a compromised
`qc`-scoped PR) could reach `prod` resources, because the role itself
wouldn't know the difference. Two roles, each trust-scoped to only match
tokens carrying `environment:prod` or `environment:qc` in their `sub`
claim, means a workflow run deployed to the `qc` GitHub Environment
*cannot even request* credentials for the `prod` role — AWS rejects the
`AssumeRoleWithWebIdentity` call before any IAM permission is even
evaluated.

**Q: What does the `sub` claim condition in the trust policy actually
check, and what happens without it?**
A: `token.actions.githubusercontent.com:sub` is GitHub's OIDC token claim
identifying *which* workflow run is asking — here constrained to
`repo:elbasha94/dp-infra-terraform:environment:prod` (and `:qc`). Without
this condition (trusting the OIDC provider alone), *any* GitHub Actions
workflow in *any* repository anywhere could present a validly-signed token
and assume this role — the provider is federated at the AWS-account level,
not scoped to your repo by default. The `sub` condition is what actually
restricts "who."

**Q: Why does `iam:AttachRolePolicy` have a `condition` restricting
`iam:PolicyARN` to exactly `AmazonSSMManagedInstanceCore`, instead of just
granting the action outright?**
A: `modules/iam` only ever needs to attach that one managed policy — but
`iam:AttachRolePolicy` without a condition would let the CI role attach
*any* policy (including one granting itself broader access) to any role
matching `${env}-*`. That's a classic privilege-escalation path: a role
that can create roles and attach arbitrary policies to them can bootstrap
its way to full account access. Pinning the allowed policy ARN closes that
off — the CI role can only ever attach the one specific policy this repo's
modules actually use.

**Q: Why is `iam:PassRole` scoped with an `iam:PassedToService` condition
on top of the resource ARN restriction?**
A: The resource ARN restriction (`role/${env}-*`) limits *which* role can
be passed; the service condition limits *what it can be passed to*.
Without it, the CI role could pass a `${env}-*` role to a different AWS
service (e.g. Lambda) that might use it in a way `modules/iam` never
intended. Pinning `iam:PassedToService = ec2.amazonaws.com` matches
exactly how this role is actually used — `aws_instance.iam_instance_profile`
— and nothing else.

**Q: Why does `ec2:*`/`rds:*` use `Resource = "*"` when IAM resources
above are scoped by ARN prefix — isn't that inconsistent with "least
privilege"?**
A: It's the practical ceiling, not a shortcut. IAM's resource-level
permission support for EC2/RDS is spotty — most create/describe/modify
actions (`RunInstances`, `CreateVpc`, `DescribeSubnets`, ...) simply don't
accept a resource ARN condition in AWS's policy engine, especially before
the resource exists. Tenant isolation for EC2/RDS in a single AWS account
is generally achieved with separate *accounts* per environment (AWS
Organizations), not IAM resource scoping within one account — that's a
larger architectural step this playground repo doesn't take. What *is*
scoped tightly here is the part that actually supports it: IAM itself, plus
the S3 state prefix.
