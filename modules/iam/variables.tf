variable "name" {
  description = "Prefix used to name the role/profile (e.g. \"prod\", \"qc\")."
  type        = string
}

variable "tags" {
  description = "Extra tags merged onto every resource."
  type        = map(string)
  default     = {}
}
