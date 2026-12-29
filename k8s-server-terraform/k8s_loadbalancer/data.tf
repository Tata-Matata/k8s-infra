data "terraform_remote_state" "core_network" {
  backend = "local"
  config = {
    path = "../core_network/terraform.tfstate"
  }
}

data "terraform_remote_state" "k8s_servers" {
  backend = "local"
  config = {
    path = "../k8s_servers/terraform.tfstate"
  }
}
