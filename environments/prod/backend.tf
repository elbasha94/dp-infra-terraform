terraform {
  backend "s3" {
    bucket       = "dp-playground-tfstate-026469581785"
    key          = "env/prod/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true # native S3 locking (Terraform >= 1.10) — no DynamoDB table needed
  }
}
