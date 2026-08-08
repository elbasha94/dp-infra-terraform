variable "name" {
  description = "Prefix used to name every resource this module creates (e.g. \"prod\", \"qc\")."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "vpc_cidr" {
  description = "CIDR range allowed to connect to MySQL on port 3306 (the VPC's own CIDR, i.e. masters/workers, never the internet)."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnet IDs for the DB subnet group (needs >= 2 AZs)."
  type        = list(string)
}

variable "engine_version" {
  description = "MySQL engine version."
  type        = string
  default     = "8.0"
}

variable "instance_class" {
  type    = string
  default = "db.t3.micro"
}

variable "allocated_storage" {
  description = "Storage in GB."
  type        = number
  default     = 20
}

variable "db_name" {
  type = string
}

variable "username" {
  type    = string
  default = "admin"
}

variable "password" {
  description = "Master password. Pass via TF_VAR_db_password or a gitignored *.auto.tfvars file — never commit it."
  type        = string
  sensitive   = true
}

variable "tags" {
  type    = map(string)
  default = {}
}
