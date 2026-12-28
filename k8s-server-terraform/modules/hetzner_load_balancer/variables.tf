variable "name" {
  description = "Name of the Hetzner Load Balancer"
  type        = string
}

variable "load_balancer_type" {
  description = "Hetzner Load Balancer tier, for example lb11"
  type        = string
}

variable "location" {
  description = "Hetzner location for the Load Balancer"
  type        = string
}

variable "subnet_id" {
  description = "ID of the private subnet to attach the Load Balancer to"
  type        = string
}

variable "subnet_cidr" {
  description = "CIDR of the private subnet used to assign the Load Balancer IP"
  type        = string
}

variable "target_server_ids" {
  description = "Worker server IDs keyed by worker name"
  type        = map(number)
}
