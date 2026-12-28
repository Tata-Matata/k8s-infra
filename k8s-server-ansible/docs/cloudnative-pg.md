# CloudNativePG: installation and responsibilities

CloudNativePG (CNPG) is the Kubernetes operator that manages PostgreSQL
clusters. Installing the operator makes PostgreSQL resources available to the
cluster; it does not create an application's database by itself.

## What the infrastructure playbook installs

[`81-install-cnpg-operator-with-helm.yaml`](../playbooks/81-install-cnpg-operator-with-helm.yaml)
installs the pinned `cloudnative-pg` Helm chart into `cnpg-system`. Helm runs
from the admin workstation and sends resources to the cluster using the local
kubeconfig.

The chart installs:

- The CNPG operator Deployment. It watches CNPG resources and reconciles them
  into PostgreSQL pods, Services, PVCs, Secrets, and other Kubernetes objects.
  It is pinned to a production worker so it remains available when ephemeral
  testing workers are removed. This placement applies only to the operator;
  each application's PostgreSQL pods are scheduled from that application's
  `Cluster` resource.
- Cluster-scoped CustomResourceDefinitions (CRDs), including `Cluster`,
  `Backup`, `Pooler`, and `ScheduledBackup`. These extend the Kubernetes API
  with CNPG-specific resource kinds.

The playbook waits for the operator Deployment and the four CRDs it checks to
be ready. The operator is installed once per cluster and can manage database
clusters in application namespaces.

## What belongs to an application

An application repository declares its own CNPG `Cluster` custom resource.
That resource describes the database it needs: PostgreSQL image/version,
instance count, storage, and initial database/owner. For example, the
`labs-gitops` repository's `k8s/base/database/postgres.yaml` declares
`labs-postgres` in namespace `labs`, with one PostgreSQL 16 instance and a
10 GiB volume using `hcloud-volumes`.

The distinction is:

```text
Infrastructure repo                 Application repo
--------------------                 ----------------
CNPG operator + CRDs  <-- watches --  CNPG Cluster resource
Hetzner CSI + StorageClass            database settings and consumers
```

The CNPG operator creates and maintains the database workload from the
application's `Cluster` resource. With a cluster named `labs-postgres`, CNPG
also creates the `labs-postgres-app` Secret used for application connections.
The Labs backend reads its `uri` key through a `secretKeyRef`; credentials
stay in the cluster Secret rather than being copied into application YAML.

## Storage relationship

The `hcloud-volumes` StorageClass is provided by the Hetzner CSI driver, not
by CNPG and not by a CNPG CRD. CNPG requests a PVC according to the
application's `Cluster` resource. Kubernetes uses that StorageClass and the
CSI driver to provision and attach the Hetzner volume. The CSI driver's
Hetzner API token is separate from the database credentials.

```text
Application Cluster resource
  -> CNPG operator creates PostgreSQL pod and PVC
  -> hcloud-volumes StorageClass invokes Hetzner CSI
  -> CSI provisions/attaches cloud volume
  -> PostgreSQL uses the mounted volume
```

If an application uses a different storage provider, its `Cluster` resource
can request a different StorageClass; the CNPG operator itself is not tied to
Hetzner.

## Operational checks

The install playbook checks the operator Deployment and the core CRDs. After
the application repository has applied its database resource, useful checks
include:

```bash
kubectl get pods -n cnpg-system
kubectl get crd clusters.postgresql.cnpg.io
kubectl get clusters.postgresql.cnpg.io -A
kubectl get pods,pvc -n labs
kubectl get secret labs-postgres-app -n labs
```

The final commands are application-specific: replace `labs` and
`labs-postgres-app` with the namespace and generated application Secret for
the database being inspected.
