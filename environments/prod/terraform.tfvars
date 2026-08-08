region = "us-east-1"

vpc_cidr             = "10.0.0.0/16"
azs                  = ["us-east-1a", "us-east-1b"]
public_subnet_cidrs  = ["10.0.0.0/24", "10.0.1.0/24"]
private_subnet_cidrs = ["10.0.10.0/24", "10.0.11.0/24"]

# Create this key pair in AWS first: aws ec2 create-key-pair --key-name dp-prod-key
key_name = "dp-prod-key"

# Restrict this to your own IP before applying, e.g. "203.0.113.5/32"
allowed_ssh_cidr = "0.0.0.0/0"

bastion_instance_type = "t3.micro"
lb_instance_type      = "t3.small"
master_instance_type  = "t3.medium"
worker_instance_type  = "t3.medium"

master_count = 3
worker_count = 3

db_name     = "dp_prod"
db_username = "admin"
# db_password is intentionally NOT set here — pass it via
# TF_VAR_db_password or a gitignored secrets.tfvars / *.auto.tfvars file.
db_instance_class = "db.t3.micro"
db_engine_version = "8.0"
