output "controlplane_public_ipv4_addresses" {
  description = "Public IPv4 addresses of control plane nodes keyed by host name"
  value = {
    for name, server in module.controlplane :
    name => server.public_ipv4_address
  }
}

output "load_balancer_public_ipv4_address" {
  description = "Public IPv4 address of the Kubernetes ingress Load Balancer"
  value       = module.hetzner_load_balancer.public_ipv4_address
}

output "load_balancer_private_ipv4_address" {
  description = "Private IPv4 address of the Kubernetes ingress Load Balancer"
  value       = module.hetzner_load_balancer.private_ipv4_address
}
