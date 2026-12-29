### before connecting first time 

check / add host names in **~/.ssh/config** 

Then to add fingerprint:

for controlplane

```
ssh-keygen -f '/home/tati/.ssh/known_hosts' -R '78.46.216.59'
ssh root@k8
```

for workers

```
ssh-keygen -f '/home/tati/.ssh/known_hosts' -R '10.50.1.1'
ssh -J root@k8 root@w1
```

### play

```
set -o pipefail
ansible-playbook \
  -i inventory/hosts.yaml \
  playbooks/cluster.yaml \
  --ask-vault-pass \
  -e @vars/vault-k8s-secrets.yaml \
  2>&1 | tee ansible-run.log
```  

The full cluster playbook can be rerun. Cilium and the Helm-managed
infrastructure releases are installed or upgraded only when their release
status, chart version, or configured values differ from the desired state.
Rollout and health checks still run to verify availability. CoreDNS is
scheduled on production Linux nodes with node affinity and a matching taint
toleration. Its rollout is checked after a scheduling change or initial CNI
installation, and the Cilium connectivity checks also test cluster DNS.