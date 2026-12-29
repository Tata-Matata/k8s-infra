module "hetzner_load_balancer" {
  source = "../modules/hetzner_load_balancer"

  name               = "k8s-public-loadbalancer"
  load_balancer_type = "lb11"
  location           = var.server_location
  subnet_id          = data.terraform_remote_state.core_network.outputs.subnet_id
  subnet_cidr        = data.terraform_remote_state.core_network.outputs.subnet_cidr
  target_server_ids  = data.terraform_remote_state.k8s_servers.outputs.worker_server_ids
}
