variable "github_org" {
  description = "GitHub org/user that owns the repo, used to scope the OIDC trust policy."
  type        = string
  default     = "elbasha94"
}

variable "github_repo" {
  description = "Repo name, used to scope the OIDC trust policy."
  type        = string
  default     = "dp-infra-terraform"
}

variable "deploy_environments" {
  description = "One deploy role per entry, trust-scoped to a matching GitHub Environment of the same name."
  type        = set(string)
  default     = ["prod", "qc"]
}
