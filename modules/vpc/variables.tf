variable "name" {
  description = "Prefix used to name every resource this module creates (e.g. \"prod\", \"qc\")."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC, e.g. 10.0.0.0/16."
  type        = string
}

variable "azs" {
  description = "Availability zones to spread subnets across. Must have at least 2 entries."
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "CIDR block for each public subnet, one per AZ, same order as var.azs."
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "CIDR block for each private subnet, one per AZ, same order as var.azs."
  type        = list(string)
}

variable "tags" {
  description = "Extra tags merged onto every resource."
  type        = map(string)
  default     = {}
}
