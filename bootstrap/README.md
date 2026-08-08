# bootstrap

Creates the one account-level, one-time resource everything else depends
on: the S3 bucket that `environments/prod` and `environments/qc` use as
their remote state backend. This is the only config in the repo that uses
**local** state — the bucket it creates is, by definition, needed *before*
a remote backend can exist.

GitHub Actions' OIDC provider and the IAM role it assumes are **not**
managed by this Terraform config — they're set up by hand in the AWS
console (see below) and referenced by ARN from GitHub, the same way any
external/pre-existing resource would be.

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

## GitHub Actions → AWS setup (manual, current state)

The CI workflow (`.github/workflows/terraform.yml`) authenticates via
OIDC federation, assuming this existing role:

```
arn:aws:iam::026469581785:role/GithubActions
```

Its trust policy already permits both `dp-infra-terraform` and
`DevOps-Brain` workflow runs (any ref, since the `sub` condition uses
`repo:elbasha94/<repo>:*`, not scoped to a specific GitHub Environment).
It currently has **AdministratorAccess** — one shared role, full account
permissions, used by both `prod` and `qc`. That's a deliberate
simplification versus the least-privilege, per-environment role design
this repo started with (see "Study questions" below for the tradeoff) —
revisit it if/when qc/prod isolation matters more than convenience.

**Steps to wire this into the repo, if not already done:**

1. **Create two GitHub Environments** (repo Settings → Environments → New
   environment): `prod` and `qc`. Required because the workflow's `plan`
   and `apply` jobs both run under `environment: ${{ matrix.environment }}`
   — without a matching Environment existing, that context has nothing to
   resolve to.
2. **On each Environment, add a variable** named `AWS_DEPLOY_ROLE_ARN` with
   value `arn:aws:iam::026469581785:role/GithubActions` (same value on
   both, since it's one shared role).
3. **(Recommended) Add a required-reviewers rule on the `prod` Environment**
   only — since the trust policy doesn't scope by Environment, this is the
   only thing left gating `prod` applies behind manual approval.
4. Push to `master`, or trigger manually via Actions → Terraform → Run
   workflow.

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
contains every resource's ID/IP and any sensitive attribute in plaintext
(Terraform state does not encrypt sensitive variable values, `sensitive =
true` only hides them from CLI output). Versioning means
an `apply` that somehow corrupts state can be rolled back to the previous
object version instead of losing your entire infrastructure's tracked
state. Encryption-at-rest is a baseline protection for that same sensitive
content sitting in S3.

**Q: What's actually being given up by using one shared
`AdministratorAccess` role instead of the two least-privilege,
per-environment roles this repo could define in Terraform?**
A: Two things. First, blast radius: a bug in the `qc` deploy, or a
compromised `qc`-scoped PR, can now reach *anything* in the AWS account —
`prod` resources, unrelated projects, billing settings — not just `qc`'s
own VPC. Scoped roles (one per environment, permissions limited to
EC2/IAM actions and IAM resources restricted to that environment's
name prefix) would contain a mistake or compromise to the blast radius of
one environment. Second, GitHub Environment isolation: because the trust
policy's `sub` condition is `repo:org/repo:*` (any ref) rather than
`repo:org/repo:environment:qc`, a workflow run doesn't need to be running
under the `qc` GitHub Environment at all to assume this role — the
Environment-based approval gate becomes a workflow-level convention you
have to remember to keep, not something AWS enforces. Both are reasonable
tradeoffs for a solo-maintainer playground repo prioritizing "it works"
over "it's contained" — the note is here so the tradeoff is a choice, not
an accident.

**Q: What would bringing back the least-privilege design actually
involve?**
A: An OIDC provider resource (or `terraform import` of the existing one,
since AWS only allows one per URL per account) plus two `aws_iam_role`
resources — one per environment — each trust-scoped with a `sub` condition
of `repo:elbasha94/dp-infra-terraform:environment:<env>` so only workflow
runs deployed to that specific GitHub Environment can assume it, and a
permissions policy scoped to exactly the actions `modules/vpc`,
`modules/iam`, and `modules/ec2` need (IAM actions
restricted by `role/${env}-*` ARN, `PassRole` pinned to
`ec2.amazonaws.com`, S3 state access pinned to that environment's own key
prefix). That's the shape this repo used before switching to the shared
admin role — reintroducing it later is additive, not a rewrite.
