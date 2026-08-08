variable "name" {
  description = "Name of this instance group, e.g. \"bastion\", \"lb\", \"master\", \"worker\"."
  type        = string
}

variable "instance_count" {
  description = "How many instances to create in this group."
  type        = number
}

variable "instance_type" {
  description = "EC2 instance type, e.g. t3.micro, t3.medium."
  type        = string
}

variable "vpc_id" {
  description = "VPC the security group is created in."
  type        = string
}

variable "subnet_ids" {
  description = "Subnets to spread instances across (round-robin via count.index)."
  type        = list(string)
}

variable "associate_public_ip" {
  description = "Whether instances get a public IP. true for bastion/lb, false for masters/workers."
  type        = bool
  default     = false
}

variable "key_name" {
  description = "Name of an existing EC2 key pair to attach for SSH access."
  type        = string
}

variable "iam_instance_profile" {
  description = "Instance profile name from modules/iam."
  type        = string
}

variable "ingress_rules" {
  description = "List of ingress rules for this group's security group."
  type = list(object({
    description = string
    from_port   = number
    to_port     = number
    protocol    = string
    cidr_blocks = list(string)
  }))
  default = []
}

variable "root_volume_size" {
  description = "Root EBS volume size in GB."
  type        = number
  default     = 20
}

variable "tags" {
  description = "Extra tags merged onto every resource."
  type        = map(string)
  default     = {}
}
