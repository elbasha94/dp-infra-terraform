data "aws_caller_identity" "current" {}

locals {
  # Account ID baked into the name so the bucket is globally unique without
  # you having to invent/remember a random suffix.
  bucket_name = "dp-playground-tfstate-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket" "state" {
  bucket = local.bucket_name

  # Guard rail: `terraform destroy` here would delete every environment's
  # state along with it. Force a manual `terraform state rm` + console
  # deletion instead of letting an apply/destroy typo do it.
  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Name    = local.bucket_name
    Purpose = "terraform-remote-state"
  }
}

# Versioning means an accidental `terraform apply` that corrupts/overwrites
# state can be recovered by restoring a previous object version.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# State files can contain sensitive resource attributes in plaintext --
# this bucket must never be reachable from outside the AWS account.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
