# environments/qc

Same module wiring as [environments/prod](../prod/README.md) — see that
README for the full study Q&A, since the concepts are identical. This file
only covers what's different.

## What differs from prod

- CIDR range: `10.1.0.0/16` instead of `10.0.0.0/16` — non-overlapping, so a
  future VPC peering between the two environments stays possible.
- State key: `env/qc/terraform.tfstate` instead of `env/prod/...`, in the
  same S3 bucket.
- Smaller instance types (`t3.micro`/`t3.small` vs `t3.small`/`t3.medium`) —
  qc doesn't need to actually serve traffic reliably, just prove the stack
  works end-to-end, so it's sized down to cost less.

## Run it

Same as prod:

```
cd environments/qc
terraform init
terraform plan
terraform apply
```

## Study question

**Q: Why apply `qc` before ever touching `prod`?**
A: Both environments share the exact same module code — if there's a bug in
`modules/vpc`, `modules/ec2`, `modules/iam`, or `modules/rds`, it will show
up identically in either environment. Finding it in `qc` costs a `t3.small`
instead of a `t3.medium`, and mistakes here don't risk anything you actually
depend on. This is the whole reason environments/prod and environments/qc
exist as separate state rather than one shared stack — they let you validate
changes cheaply before they touch the environment that matters.
