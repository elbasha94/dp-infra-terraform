module "vpc" {
  source = "../../modules/vpc"

  name                 = "prod"
  vpc_cidr             = var.vpc_cidr
  azs                  = var.azs
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
}

module "iam" {
  source = "../../modules/iam"

  name = "prod"
}

module "bastion" {
  source = "../../modules/ec2"

  name                 = "prod-bastion"
  instance_count       = 1
  instance_type        = var.bastion_instance_type
  vpc_id               = module.vpc.vpc_id
  subnet_ids           = module.vpc.public_subnet_ids
  associate_public_ip  = true
  key_name             = var.key_name
  iam_instance_profile = module.iam.instance_profile_name

  ingress_rules = [
    {
      description = "SSH from allowed admin CIDR"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [var.allowed_ssh_cidr]
    }
  ]
}

module "lb" {
  source = "../../modules/ec2"

  name                 = "prod-lb"
  instance_count       = 1
  instance_type        = var.lb_instance_type
  vpc_id               = module.vpc.vpc_id
  subnet_ids           = module.vpc.public_subnet_ids
  associate_public_ip  = true
  key_name             = var.key_name
  iam_instance_profile = module.iam.instance_profile_name

  ingress_rules = [
    {
      description = "HTTP"
      from_port   = 80
      to_port     = 80
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    },
    {
      description = "HTTPS"
      from_port   = 443
      to_port     = 443
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    },
    {
      description = "SSH from allowed admin CIDR"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [var.allowed_ssh_cidr]
    }
  ]
}

module "masters" {
  source = "../../modules/ec2"

  name                 = "prod-master"
  instance_count       = var.master_count
  instance_type        = var.master_instance_type
  vpc_id               = module.vpc.vpc_id
  subnet_ids           = module.vpc.private_subnet_ids
  associate_public_ip  = false
  key_name             = var.key_name
  iam_instance_profile = module.iam.instance_profile_name

  ingress_rules = [
    {
      description = "Kubernetes API server"
      from_port   = 6443
      to_port     = 6443
      protocol    = "tcp"
      cidr_blocks = [var.vpc_cidr]
    },
    {
      description = "etcd client/peer"
      from_port   = 2379
      to_port     = 2380
      protocol    = "tcp"
      cidr_blocks = [var.vpc_cidr]
    },
    {
      description = "kubelet API, scheduler, controller-manager"
      from_port   = 10250
      to_port     = 10252
      protocol    = "tcp"
      cidr_blocks = [var.vpc_cidr]
    },
    {
      description = "SSH from allowed admin CIDR (via bastion)"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [var.vpc_cidr]
    },
    {
      description = "CNI pod network (VXLAN/BGP/etc — exact ports depend on the CNI plugin you pick)"
      from_port   = 0
      to_port     = 65535
      protocol    = "-1"
      cidr_blocks = [var.vpc_cidr]
    }
  ]
}

module "workers" {
  source = "../../modules/ec2"

  name                 = "prod-worker"
  instance_count       = var.worker_count
  instance_type        = var.worker_instance_type
  vpc_id               = module.vpc.vpc_id
  subnet_ids           = module.vpc.private_subnet_ids
  associate_public_ip  = false
  key_name             = var.key_name
  iam_instance_profile = module.iam.instance_profile_name

  ingress_rules = [
    {
      description = "kubelet API"
      from_port   = 10250
      to_port     = 10250
      protocol    = "tcp"
      cidr_blocks = [var.vpc_cidr]
    },
    {
      description = "NodePort services"
      from_port   = 30000
      to_port     = 32767
      protocol    = "tcp"
      cidr_blocks = [var.vpc_cidr]
    },
    {
      description = "SSH from allowed admin CIDR (via bastion)"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [var.vpc_cidr]
    },
    {
      description = "CNI pod network (VXLAN/BGP/etc — exact ports depend on the CNI plugin you pick)"
      from_port   = 0
      to_port     = 65535
      protocol    = "-1"
      cidr_blocks = [var.vpc_cidr]
    }
  ]
}

module "rds" {
  source = "../../modules/rds"

  name           = "prod"
  vpc_id         = module.vpc.vpc_id
  vpc_cidr       = var.vpc_cidr
  subnet_ids     = module.vpc.private_subnet_ids
  db_name        = var.db_name
  username       = var.db_username
  password       = var.db_password
  instance_class = var.db_instance_class
  engine_version = var.db_engine_version
}
