# modules/rds

Single-AZ MySQL instance, reachable only from inside the VPC.

## What gets created

- `aws_db_subnet_group` — tells RDS which subnets it's allowed to place the
  DB (and its standby, if Multi-AZ) into. Requires subnets in at least 2 AZs
  even for a single-AZ instance.
- `aws_security_group` — allows port 3306 only from `var.vpc_cidr`, i.e.
  from masters/workers inside the VPC; nothing from the internet.
- `aws_db_instance` — the actual managed MySQL instance.

## Study questions

**Q: Why does a *single-AZ* database still need a subnet group spanning 2
AZs?**
A: AWS requires it structurally — `aws_db_subnet_group` must reference
subnets in ≥2 AZs regardless of whether the instance itself is Multi-AZ,
so that you *can* flip `multi_az = true` later (or AWS can fail over during
maintenance) without a subnet group migration. It's a one-time constraint
paid up front for flexibility later.

**Q: Why `publicly_accessible = false` *and* a security group restricted to
the VPC CIDR — isn't one of those redundant?**
A: Same defense-in-depth idea as the private subnets in `modules/vpc`.
`publicly_accessible = false` means AWS won't even assign the DB a public
DNS name/IP, so there's no route in from the internet at the network layer.
The security group is the second, independent layer — even if
`publicly_accessible` were ever flipped to `true` by mistake, the SG would
still block anything outside the VPC CIDR.

**Q: Why is `password` marked `sensitive = true`, and why isn't there a
default value?**
A: `sensitive = true` makes Terraform redact the value from `plan`/`apply`
CLI output and from `terraform show` — it's still stored in plaintext in the
state file (state itself needs to be protected, e.g. S3 bucket encryption +
restricted IAM access), but it stops the password leaking into logs or a
CI job's console output. No default forces you to supply it explicitly via
`TF_VAR_db_password` or a gitignored `*.auto.tfvars` — a default would risk
someone forgetting to override it and shipping a known password.

**Q: Why `skip_final_snapshot = true` and `deletion_protection = false`?**
A: This is a study/playground environment where you want `terraform destroy`
to actually tear everything down cleanly, including the database, without
manual cleanup steps (deleting a leftover final snapshot, disabling deletion
protection by hand). In a real production environment you'd flip both —
`deletion_protection = true` and let `skip_final_snapshot` default to
`false` — so an accidental `terraform destroy` can't silently take
production data with it.

**Q: Why `multi_az = false` here when prod is supposed to be the more
resilient environment?**
A: Cost, consistent with the single NAT Gateway decision in `modules/vpc` —
Multi-AZ roughly doubles the RDS bill (standby replica + synchronous
replication). This module exposes `multi_az` implicitly as something you
could promote to a variable and set `true` for `prod` once this is real
infrastructure rather than a study environment; today both environments
match to keep the example simple.
