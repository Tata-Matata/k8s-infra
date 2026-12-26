# Traefik, cert-manager, and Hetzner DNS challenges

These are shared infrastructure components. Together they let an application
repo declare an HTTPS route without installing its own ingress controller or
certificate automation.

The playbooks run Helm and kubectl from the admin workstation against the
cluster kubeconfig. Helm installs the controllers into the cluster; it does
not run inside the application or on each Kubernetes node. Chart versions are
pinned in `inventory/group_vars/k8s_cluster.yaml`.

## What each component does

| Component | Namespace | Installed/configured by | Responsibility |
|---|---|---|---|
| Traefik | `traefik` | [`82-install-traefik-with-helm.yaml`](../playbooks/82-install-traefik-with-helm.yaml) | Watches Kubernetes `Ingress` resources for the `traefik` class, accepts HTTPS traffic, and routes it to the referenced Service. |
| cert-manager | `cert-manager` | [`83-install-cert-manager-with-helm.yaml`](../playbooks/83-install-cert-manager-with-helm.yaml) | Installs CRDs (`crds.enabled=true`) and controller components (`cert-manager`, `cainjector`, and its admission webhook) on production workers. It watches `Certificate` resources and annotated Ingresses, completes ACME challenges, stores issued certificates in Kubernetes Secrets, and renews them. |
| Hetzner DNS webhook | `cert-manager` | [`84-install-hetzner-dns-webhook-with-helm.yaml`](../playbooks/84-install-hetzner-dns-webhook-with-helm.yaml) | Runs on production workers and implements cert-manager's DNS-01 solver by creating and removing ACME TXT records through the Hetzner Cloud DNS API. |
| `letsencrypt-prod` ClusterIssuer | Cluster-scoped | Also configured by the DNS webhook playbook | Tells cert-manager to use Let's Encrypt production and the Hetzner webhook for DNS-01 challenges. It can be referenced from application namespaces. |

The webhook is not a DNS server and does not route application traffic. It
only helps cert-manager prove control of a DNS name during certificate
issuance. The API token Secret it reads is created in the `cert-manager`
namespace; keep the token in the infrastructure/Vault workflow, not an
application repository.

There are two different webhooks in this setup: cert-manager's own admission
webhook validates cert-manager resources, while the Hetzner DNS webhook is a
separate ACME solver plugin that changes DNS records.

## Installation order

The cluster workflow installs Traefik, then cert-manager, then the Hetzner DNS
webhook and shared ClusterIssuer. Traefik and cert-manager are independent;
the DNS solver and ClusterIssuer require cert-manager's CRDs and controller to
be installed first. The app repo should use `letsencrypt-prod` only after the
shared issuer has been configured.

## Request and traffic flow

There are two related flows: certificate issuance and normal HTTPS requests.

### 1. Certificate issuance (DNS-01)

An application declares an Ingress with a hostname, a TLS Secret name, and
the `cert-manager.io/cluster-issuer: letsencrypt-prod` annotation. The
Ingress class must be `traefik`; this cluster does not make Traefik the
default IngressClass. cert-manager's ingress-shim sees the annotation and TLS
section and creates a `Certificate` resource. Alternatively, the app can
declare a `Certificate` explicitly.

Then:

1. cert-manager creates an ACME Order and Challenge for the hostname.
2. The `letsencrypt-prod` ClusterIssuer selects DNS-01 and identifies the
   installed webhook using `groupName: acme.hetzner.com` and
   `solverName: hetzner`.
3. cert-manager asks the webhook to create the `_acme-challenge` TXT record.
   The webhook reads the `hetzner` Secret in namespace `cert-manager` and uses
   its token to update the zone through the Hetzner Cloud DNS API.
4. Let's Encrypt looks up the TXT record and validates the challenge.
5. After validation, cert-manager stores the certificate and private key in
   the TLS Secret named by the Ingress (in that Ingress's namespace), then
   removes the temporary challenge record.

The application's ordinary DNS record (A/AAAA or CNAME) is separate. It must
already direct the hostname to the public ingress endpoint. The webhook
manages the temporary ACME TXT record; it does not create or update the
application's public address record.

### 2. Normal HTTPS request

The Traefik Helm values configure two replicas, a `traefik` IngressClass, and
the `websecure` entrypoint. HTTPS is exposed using NodePort `30443`:

```text
client :443
  -> public load balancer/firewall forwards to node TCP :30443
  -> Traefik Service :443
  -> Traefik pod :8443 (websecure)
  -> Ingress host/path rule
  -> application Service (for example, labs-frontend:80)
  -> application pod
```

Traefik terminates TLS using the certificate Secret referenced by the
Ingress, then routes the request to the application's Service. For a
frontend/backend application, Traefik typically routes to the frontend
Service; the frontend can call the backend through its in-cluster Service.
The PostgreSQL Service stays internal and should not be exposed through this
Ingress.

The current Traefik values intentionally do not expose the `web` HTTP
entrypoint. This is HTTPS-only, not an HTTP-to-HTTPS redirect: HTTP requests
cannot reach Traefik through the configured Service. The firewall or public
load balancer must allow HTTPS and forward it to NodePort `30443`.

## Example application Ingress

This is an illustrative app-owned resource. Replace the hostname and Service
with the application's values:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: app
  namespace: app
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
    traefik.ingress.kubernetes.io/router.entrypoints: websecure
spec:
  ingressClassName: traefik
  tls:
    - hosts:
        - app.example.com
      secretName: app-example-com-tls
  rules:
    - host: app.example.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: app-frontend
                port:
                  number: 80
```

The Ingress is app-owned. The ClusterIssuer, cert-manager, DNS webhook,
Hetzner token Secret, and Traefik controller are shared infrastructure.
Argo CD can sync the app-owned Ingress along with the app's Deployments and
Services.

## Where to look when troubleshooting

```bash
kubectl get ingress -A
kubectl get certificates,certificaterequests,orders,challenges -A
kubectl get pods -n cert-manager
kubectl get svc -n traefik
```

For certificate failures, describe the app's `Certificate` and the related
`Challenge`; their events show which ACME step failed. For routing failures,
check that the Ingress has `ingressClassName: traefik`, its host/path points
to an existing Service and port, the TLS Secret exists in the same namespace,
and public HTTPS reaches NodePort `30443`.
