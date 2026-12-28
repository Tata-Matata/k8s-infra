resource "hcloud_load_balancer" "ingress" {
  name               = var.name
  load_balancer_type = var.load_balancer_type
  location           = var.location

  algorithm {
    type = "round_robin"
  }

}

resource "hcloud_load_balancer_network" "private" {
  load_balancer_id        = hcloud_load_balancer.ingress.id
  subnet_id               = var.subnet_id
  ip                      = cidrhost(var.subnet_cidr, 100)
  enable_public_interface = true
}

resource "hcloud_load_balancer_service" "https" {
  load_balancer_id = hcloud_load_balancer.ingress.id
  protocol         = "tcp"
  listen_port      = 443
  destination_port = 30443
  proxyprotocol    = false

  health_check {
    interval = 15
    port     = 30443
    protocol = "tcp"
    retries  = 3
    timeout  = 10
  }
}

resource "hcloud_load_balancer_target" "workers" {
  for_each = var.target_server_ids

  load_balancer_id = hcloud_load_balancer.ingress.id
  server_id        = each.value
  type             = "server"
  use_private_ip   = true

  depends_on = [hcloud_load_balancer_network.private]
}
