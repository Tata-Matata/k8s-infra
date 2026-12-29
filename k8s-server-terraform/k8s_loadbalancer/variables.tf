variable "hcloud_token" {
  type        = string
  description = "Hetzner Cloud API token"
  sensitive   = true
}

variable "server_location" {
  type        = string
  description = "Hetzner location for the Load Balancer"
  default     = "nbg1"
}
