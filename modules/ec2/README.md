# modules/ec2

Generic, reusable "instance group" module: one security group + N identical
EC2 instances. Each environment instantiates this module four times (bastion,
lb, masters, workers) with different `instance_count`, `instance_type`,
`subnet_ids`, and `ingress_rules`.

## What gets created

- `data "aws_ami" "ubuntu"` — looks up the latest Ubuntu 22.04 AMI at plan
  time instead of hardcoding an AMI ID.
- `aws_security_group` — one per instance group, with ingress rules passed
  in as a variable and a single "allow all" egress rule.
- `aws_instance` × `var.instance_count` — the actual EC2 instances,
  distributed across `var.subnet_ids` via `element()` + `count.index`.

## Study questions

**Q: Why look up the AMI with a data source instead of hardcoding an AMI
ID?**
A: AMI IDs are region-specific (the same Ubuntu image has a different ID in
`us-east-1` vs `eu-west-1`) and Canonical publishes new IDs for every patch
release. A hardcoded ID would break the moment you deploy to a different
region, and would silently drift out of date. `most_recent = true` combined
with the `owners` filter (Canonical's account ID) always resolves to the
current image without you tracking IDs by hand — the tradeoff is that
re-running `plan` after Canonical ships a new AMI can propose replacing
instances, so pin `most_recent = false` with an explicit AMI ID later if you
want stability over freshness.

**Q: What does `element(var.subnet_ids, count.index)` do, and why not just
`var.subnet_ids[count.index]`?**
A: Both work when `count.index` is within range. `element()` wraps around
using modulo — so 3 masters across 2 subnets get index 0, 1, 0 instead of
erroring on the 3rd instance for being out of bounds. It's what lets 3
masters (odd number, for etcd quorum) spread across exactly 2 AZs cleanly.

**Q: Why is `ingress_rules` a variable instead of being hardcoded per
group inside this module?**
A: This module doesn't know whether it's building a bastion (SSH only), an
LB (80/443 from the internet), or masters (Kubernetes API/etcd ports from
the VPC only) — that's a decision made by the caller (`environments/*/main.tf`)
based on the instance group's role. Keeping the module generic means one
piece of code to maintain instead of four near-duplicates.

**Q: Why `create_before_destroy = true` on the security group?**
A: Security groups can't be deleted while something still references them.
Without this, changing `ingress_rules` in a way that forces SG replacement
would try to destroy the old SG before the new one exists — but the
instances still point at the old one, so the destroy fails. Creating the
replacement first, then re-pointing instances, then destroying the old SG
avoids that dependency deadlock.

**Q: Why does `associate_public_ip_address` need to be set explicitly here
instead of relying on the subnet's `map_public_ip_on_launch`?**
A: `map_public_ip_on_launch` on the subnet is only a *default* — it still
needs the instance to not override it. Being explicit here means masters and
workers (deployed with `associate_public_ip = false`) never accidentally end
up with a public IP even if someone changes the subnet's default later; the
instance's own setting always wins.

**Q: Why `encrypted = true` on the root volume?**
A: EBS encryption is free, has no performance penalty on modern instance
types, and there's no real reason not to enable it — this covers etcd data
on the masters and any local state on the workers.
