# dp-infra-terraform

AWS infrastructure for a self-managed kubeadm Kubernetes cluster: one VPC per
environment, 3 control-plane nodes, 3 worker nodes, a bastion host, an EC2
instance running Traefik as the public load balancer, and a MySQL RDS
instance. Two environments (`prod`, `qc`) share the same module code and
differ only in sizing/CIDR via `terraform.tfvars`.

**Scope**: this repo provisions AWS resources only. Installing/joining
Kubernetes itself (`kubeadm init`, `kubeadm join`, CNI setup) is a separate
job for `dp-infra-ansible`, not something Terraform does.

## Architecture

```
                              Internet
                                 │
                     ┌───────────┴───────────┐
                     │   DNS → LB public IP   │
                     └───────────┬───────────┘
                                 │
                    ┌────────────┴────────────┐
                    │    VPC (10.0.0.0/16)     │
                    │                          │
   ┌────────────────┼──── public subnets ──────┼────────────────┐
   │  AZ-a           │                          │  AZ-b          │
   │  ┌───────────┐  │                          │                │
   │  │  bastion  │  │       ┌───────────┐      │                │
   │  │ (SSH jump)│  │       │  lb (EC2) │      │                │
   │  └───────────┘  │       │  Traefik  │      │                │
   │                 │       └───────────┘      │                │
   │  ┌───────────┐  │                          │                │
   │  │ NAT gateway│ │                          │                │
   │  └───────────┘  │                          │                │
   └─────────────────┼──────────────────────────┼────────────────┘
                      │                          │
   ┌──────────────────┼──── private subnets ─────┼────────────────┐
   │  AZ-a             │                          │  AZ-b          │
   │  master-1  master-3   worker-1  worker-3     │                │
   │  master-2             worker-2                                │
   │                                                                │
   │  RDS MySQL (db_subnet_group spans both AZs)                   │
   └─────────────────────────────────────────────────────────────┘
```

- Only the bastion and the Traefik `lb` instance have public IPs.
- Masters, workers, and RDS live in private subnets — reachable only from
  inside the VPC, with outbound internet via a single NAT Gateway.
- DNS for your domain should point at the `lb` instance's public IP (see
  `terraform output lb_public_ip` after apply) — Traefik there is what
  routes `Host()` rules to whatever's actually serving traffic behind it.

## Layout

```
bootstrap/          # run once, local state — creates the S3 state bucket
modules/
  vpc/               # VPC, subnets, NAT gateway, route tables
  iam/                # shared EC2 instance role/profile (SSM access)
  ec2/                # generic instance-group module (SG + N instances)
  rds/                # MySQL RDS instance
environments/
  prod/               # 3× t3.medium masters/workers, t3.small LB
  qc/                 # 3× t3.small masters/workers, t3.micro LB
```

Each module and environment has its own `README.md` written as **study
notes** — a Q&A walkthrough of what each resource block does and why. Read
those alongside the `.tf` files, not instead of them.

## Workflow

```
cd bootstrap && terraform init && terraform apply   # once, ever
cd ../environments/qc && terraform init && terraform plan && terraform apply
cd ../prod && terraform init && terraform plan && terraform apply
```

Apply `qc` before `prod` — same module code, cheaper mistake if something's
wrong. See [environments/qc/README.md](environments/qc/README.md) for why.

## CI/CD

`.github/workflows/terraform.yml` runs `terraform plan` on pull requests and
`terraform apply` on push to `master` (or manually via workflow_dispatch),
authenticating to AWS via GitHub OIDC federation — no AWS access key is ever
stored as a GitHub secret. `bootstrap/oidc.tf` creates the OIDC provider and
one IAM role per environment. See
[bootstrap/README.md](bootstrap/README.md) for the one-time AWS + GitHub
setup steps (GitHub Environments, required reviewers on `prod`, wiring the
role ARNs and DB password as Environment variables/secrets) and the study
Q&A on how the trust policy is scoped.

## Study questions (repo-wide concepts)

**Q: Why split into `modules/` + `environments/` instead of one flat set of
`.tf` files per environment?**
A: `modules/` holds the *shape* of the infrastructure (a VPC has subnets and
a NAT gateway; an instance group has a security group and N instances) —
written once, reviewed once. `environments/` holds the *values* for a
specific deployment (this VPC's CIDR is 10.0.0.0/16, this cluster has 3
masters at t3.medium). Without the split, fixing a bug in how security
groups are built means fixing it in `prod/main.tf` *and* `qc/main.tf`
separately, and the two inevitably drift apart over time.

**Q: Why does each environment get its own state file instead of one
shared state with a `terraform workspace` per environment?**
A: Workspaces share the same backend configuration and the same
`.tf` code path, which makes it easy to `apply` while pointed at the wrong
workspace by accident — a classic way to apply prod-sized changes to qc or
vice versa. Separate `environments/prod` and `environments/qc` directories
force you to `cd` into the one you mean, and each has its own explicit
`backend.tf` — there's no ambient "current workspace" to get wrong.

**Q: What's actually inside the state file, and why does it matter that
it's remote (S3) instead of a local file?**
A: State is Terraform's record of every resource it's created and their
current attributes (IDs, IPs, even the RDS password in plaintext) — it's
what `plan` diffs your `.tf` code against to figure out what changed. Local
state only exists on one machine, so a second person (or your CI pipeline)
running `apply` has no idea what the first person already created and will
try to create duplicates or fight over changes. Remote state in S3, with
locking (`use_lockfile = true`), gives everyone the same source of truth and
stops two applies from racing.

**Q: Why one shared IAM role (`modules/iam`) instead of tighter,
per-instance-group permissions?**
A: All four instance groups need identical permissions today — SSM Session
Manager access, nothing else. A shared role keeps the study surface small;
[modules/iam/README.md](modules/iam/README.md) has the fuller answer on when
splitting it would become worth it.

**Q: Where would you add a Kubernetes-aware load balancer instead of a
single Traefik EC2 instance?**
A: Not covered by this repo on purpose — an AWS Network Load Balancer in
front of the 3 masters (for API server HA) or in front of the workers (for
ingress HA) is a reasonable next step once the base cluster exists, but it's
a second module to design deliberately rather than bolt on here. The current
single `lb` EC2 instance is itself a single point of failure; that's an
accepted tradeoff for a study environment, not something to copy into a real
production design without revisiting it.
