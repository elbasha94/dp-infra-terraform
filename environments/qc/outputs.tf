output "vpc_id" {
  value = module.vpc.vpc_id
}

output "bastion_public_ip" {
  value = module.bastion.public_ips[0]
}

/* commented out along with module "lb"/"masters"/"workers" in main.tf
output "lb_public_ip" {
  value = module.lb.public_ips[0]
}

output "master_private_ips" {
  value = module.masters.private_ips
}

output "worker_private_ips" {
  value = module.workers.private_ips
}
*/
