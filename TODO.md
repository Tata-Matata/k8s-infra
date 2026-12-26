1. TF state on Hashicorp
2. PACKER + Hetzner snapshot for golden image
3. before adding multiple control planes, provision a stable private Kubernetes API endpoint (internal load balancer or private DNS/VIP) and point both control_plane_endpoint and cilium_k8s_service_host at it
4. automate synchronization of Terraform outputs for control plane public IPs and node private IPs into k8s-server-ansible/inventory/hosts.yaml. As well as gateway ip that Hetzner generates when creating network and subnet
5. CI/CD for Ansible: 
   -  ansible-lint for style, bad patterns, and common mistakes.
   -  ansible-playbook --syntax-check for basic validity.
   -  molecule for role/playbook testing, often with Docker, Podman, or ephemeral VMs.
   -  testinfra or plain verification tasks for post-provision assertions.
  
6. CI/CD for terraform: 
   - terraform fmt -check for formatting.
   - terraform validate for config validity.
   - tflint for Terraform-specific linting.
   - tfsec or checkov for security/policy checks.
   - terratest or native terraform test for deeper module/integration testing.
  
7. static analysis
   - tfsec, checkov, terrascan, kics
   - gitleaks

8. CIS-CAT Lite or OpenSCAP in CI pipeline - at which stage? fail on non-waived findings, implement fixes in Ansible? publish report as artifact. on PR, before merge? CHECK LICENSE before using in the pipeline

9. overall script to run all Terraform configs  
10. tighten private-network east-west access between Kubernetes nodes: evaluate host-level Linux firewalling on private interfaces (for example `iptables` or nftables) so only the required Kubernetes, kubelet, CNI, and observability ports remain open instead of today's broad private-network reachability
11. add autocomplete configuration for kubectl on controlplane
    # kubectl alias
alias k=kubectl

# kubectl autocomplete
source <(kubectl completion bash)

# autocomplete for alias k
complete -o default -F __start_kubectl k
