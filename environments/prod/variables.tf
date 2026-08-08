variable "region" {
  type    = string
  default = "us-east-1"
}

variable "vpc_cidr" {
  type = string
}

variable "azs" {
  type = list(string)
}

variable "public_subnet_cidrs" {
  type = list(string)
}

variable "private_subnet_cidrs" {
  type = list(string)
}

variable "key_name" {
  description = "Name of an existing EC2 key pair (create it in the AWS console/CLI first)."
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "CIDR allowed to SSH into the bastion. Restrict this to your own IP (x.x.x.x/32), not 0.0.0.0/0."
  type        = string
}

variable "bastion_instance_type" {
  type = string
}

variable "lb_instance_type" {
  type = string
}

variable "master_instance_type" {
  type = string
}

variable "worker_instance_type" {
  type = string
}

variable "master_count" {
  type    = number
  default = 3
}

variable "worker_count" {
  type    = number
  default = 3
}
