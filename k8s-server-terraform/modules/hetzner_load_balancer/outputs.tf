output "public_ipv4_address" {
  description = "Public IPv4 address of the Load Balancer"
  value       = hcloud_load_balancer.ingress.ipv4
}

output "private_ipv4_address" {
  description = "Private IPv4 address of the Load Balancer"
  value       = hcloud_load_balancer_network.private.ip
}
