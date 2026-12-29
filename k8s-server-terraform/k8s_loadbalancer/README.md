# Kubernetes Load Balancer

This Terraform root manages the ingress Load Balancer separately from the
control-plane and worker servers. It reads subnet data from `core_network` and
worker server IDs from `k8s_servers`.

The `k8s_servers` root currently owns the existing Load Balancer in its state.
Applying the updated `k8s_servers` configuration will therefore plan to destroy
that Load Balancer, which is appropriate when testing server creation without
the Load Balancer. Its apply also publishes the `worker_server_ids` output
needed by this root.

Do not apply this root while the Load Balancer is still managed by the
`k8s_servers` state. After the server root has removed it, this root can create
and manage the Load Balancer independently.

Run Terraform commands from this directory. Provide `hcloud_token` through
your usual secure variable mechanism; do not commit credentials.
