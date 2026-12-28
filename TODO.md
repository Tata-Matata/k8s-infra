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

12. Set up private WireGuard access to the cluster (deferred; use Argo CD
    `kubectl port-forward` for now)
    - Use `controlplane-1` as the WireGuard gateway; it already has public and
      private interfaces and acts as the NAT gateway for private-only workers.
    - Before choosing a VPN range, check for overlap with home/LAN/VPN networks.
      Example only: `10.77.0.0/24`, with `10.77.0.1` on the gateway and
      `10.77.0.2/32` on the laptop.
    - Allow WireGuard UDP (commonly `51820`) through the Hetzner firewall to
      `controlplane-1`. If the laptop's public IP changes, the UDP rule may
      need a broader source range; WireGuard peer keys still authenticate the
      tunnel. Keep the existing SSH and Kubernetes API firewall restrictions
      until VPN access has been tested.
    - Generate a unique keypair per device. Keep private keys out of Git and
      Ansible inventory; revoke a device by removing its peer configuration.
    - Configure split tunneling. The laptop peer should use
      `AllowedIPs = 10.50.0.0/16` for the cluster private network, not
      `0.0.0.0/0` or `::/0`. Normal internet traffic should continue through
      the laptop's usual connection. On the gateway, the laptop peer should
      be assigned only its tunnel address (for example `10.77.0.2/32`).
    - Enable/retain IPv4 forwarding and add persistent, idempotent forwarding
      rules between the WireGuard interface and the private NIC without
      disrupting the existing worker egress NAT. Decide and test the return
      path for VPN-client traffic: either route the VPN subnet back through
      the gateway or masquerade that traffic toward the private network.
    - Route only required private destinations at first. The cluster private
      network is `10.50.0.0/16`; pod and Service CIDRs are not needed just to
      reach node-private endpoints. Check whether kubeconfig points to a
      reachable API address over the tunnel.
    - Import the client profile into a desktop WireGuard client or
      NetworkManager. Connecting the VPN should run in the background without
      a terminal; disconnecting it restores normal local routing.
    - Later, use private DNS (or a local hosts entry) for stable private URLs
      such as Argo CD and Grafana. Keep their endpoints off the public
      Load Balancer; Grafana can query Prometheus through its in-cluster
      Service while the browser reaches Grafana over the VPN.

13. Configure Argo CD local users and least-privilege RBAC in Helm values.
    New users inherit permissions from `argocd-rbac-cm`'s default policy
    unless explicit rules grant them more. Since the Helm release manages
    Argo CD's ConfigMap, persist account entries and RBAC settings in
    `k8s-server-ansible/playbooks/templates/argocd-values.yaml.j2` rather than
    relying on manual ConfigMap edits; consider disabling the built-in admin
    only after a replacement account is verified.
