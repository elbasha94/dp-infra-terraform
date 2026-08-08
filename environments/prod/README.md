# environments/prod

Wires `modules/vpc`, `modules/iam`, and `modules/ec2` (×4: bastion, lb,
masters, workers) together for the `prod` environment. See the top-level
[README](../../README.md) for the overall architecture.

## Before you run this

1. `bootstrap/` must already be applied (creates the S3 state bucket this
   environment's `backend.tf` points at).
2. Create an EC2 key pair matching `key_name` in `terraform.tfvars`:
   `aws ec2 create-key-pair --key-name dp-prod-key --query 'KeyMaterial' --output text > dp-prod-key.pem`
3. Set `allowed_ssh_cidr` in `terraform.tfvars` to your own IP (`/32`), not
   `0.0.0.0/0` — the checked-in default is deliberately open so `plan` works
   out of the box, but you should not `apply` it that way.

## Run it

```
cd environments/prod
terraform init
terraform plan
terraform apply
```

## Study questions

**Q: Why is `terraform.tfvars` committed to git here, when secrets usually
aren't?**
A: Everything in it (CIDRs, instance types, counts) is configuration, not a
secret — committing it is what makes the environment reproducible and
reviewable in a PR. If a genuinely sensitive value were ever added to this
environment (a database password, an API key), the pattern to follow is
keeping it out of this file entirely and supplying it out-of-band (an env
var or a gitignored `*.auto.tfvars` file) so it never ends up in git
history — see `.gitignore` at the repo root for what's already excluded.

**Q: Why does `backend.tf` hardcode the bucket name and region instead of
reading them from a variable?**
A: Terraform resolves backend configuration before it evaluates any
variables — the backend has to be known just to know *where to fetch state
from*, which is chicken-and-egg with variables that might themselves live in
that state. This is a hard Terraform constraint, not a style choice: backend
blocks only accept literals (or `-backend-config` CLI/file overrides), never
`var.*` references.

**Q: What does `use_lockfile = true` actually prevent?**
A: Without locking, two people (or two CI runs) running `terraform apply`
against the same state at the same time can race — both read the same
state, both compute a plan, and whichever finishes last silently overwrites
the other's changes. With `use_lockfile`, Terraform writes a lock marker
next to the state object in S3 before it starts, and a second `apply`
attempting to run concurrently fails fast with "state locked" instead of
corrupting it.

**Q: Why does the `key` differ between `environments/prod/backend.tf`
(`env/prod/terraform.tfstate`) and `environments/qc/backend.tf`
(`env/qc/terraform.tfstate`) but the `bucket` stays the same?**
A: This is what gives prod and qc **separate state** while sharing one
bucket — the `key` is effectively the file path *inside* the bucket. Two
environments could share a bucket safely forever as long as their keys never
collide; if they used the same key, `qc`'s `apply` would silently overwrite
`prod`'s state.

**Q: Why 3 master nodes specifically, and not 1 or 2?**
A: etcd (the datastore kubeadm control planes rely on) requires a *quorum*
majority to keep writing during a failure. With 1 master there's no
redundancy at all. With 2, losing either one leaves 1 out of 2 — not a
majority — so the cluster stops accepting writes; 2 masters is strictly
worse than 1 for availability, not better. 3 is the smallest odd number
that tolerates a single node failure while still having a majority (2 of 3)
left standing.
