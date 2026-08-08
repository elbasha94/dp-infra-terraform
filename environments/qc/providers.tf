provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Environment = "qc"
      ManagedBy   = "terraform"
      Project     = "dp-infra"
    }
  }
}
