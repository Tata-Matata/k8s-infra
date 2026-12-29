# Hetzner server networking

This module creates Hetzner Cloud servers attached to the cluster's private
network and supplies role-specific cloud-init user-data. It is important to
separate the provider-side network from the guest operating system's network
configuration: attaching a server to a Hetzner network does not by itself
prove that Linux has an address and usable routes on the corresponding NIC.

## Responsibility boundaries

### Hetzner Cloud / Terraform

The core-network module creates an `hcloud_network` and an `hcloud_network_subnet`
of type `cloud` (see [`../core_network/network.tf`](../core_network/network.tf)).
Hetzner operates the virtual network and its gateway. There is no separate
gateway resource in this Terraform configuration.

The server module attaches each VM through the `network` block in
[`server.tf`](./server.tf). Its `ip` is calculated as
`cidrhost(var.subnet_cidr, var.host_offset)` in the module's `variables.tf`.
The offsets are configured in `k8s_servers`: workers use low addresses and
control planes use the reserved higher range. This tells Hetzner which private
address to assign to each server; it does not directly install that address or
a route in the guest kernel.

The `hcloud_network_route` in
[`k8s_servers/main.tf`](../../k8s_servers/main.tf) is also provider-side
configuration. It sends `0.0.0.0/0` traffic on the Hetzner network toward the
private IP of the NAT control plane. It does not create a Linux default route
inside a worker. The worker must first send packets to the Hetzner private
gateway using its own guest route.

### Guest operating system

The VM sees a virtual NIC, with a MAC address and a Linux interface name such
as `enp7s0`. Linux still needs the interface to be activated and configured
with an address and routes. Depending on the image and configuration, this can
happen through DHCP, cloud-init's datasource network configuration, or
user-data that writes Netplan configuration.

On the Ubuntu image used here, cloud-init consumes datasource/network
configuration and uses the system's network renderer. Netplan translates its
YAML configuration into backend configuration, and `systemd-networkd` applies
that configuration to the kernel. These are guest-side steps; Hetzner's
control plane cannot guarantee that they completed successfully.

Netplan is declarative. It can generate configuration for a named interface
such as `enp7s0` even if that interface is not yet up. Once the device is
available, the backend can apply matching configuration to it. Netplan does
not create the virtual NIC or assign the Hetzner-side network membership.

## Network and routing model

The example network used during the reported incident had:

| Item | Example value |
| --- | --- |
| Hetzner network | `10.50.0.0/16` |
| Private subnet | `10.50.1.0/24` |
| Hetzner private gateway | `10.50.0.1` |
| Control-plane private IP from metadata | `10.50.1.101` |
| Worker private IPs | `10.50.1.1`, `10.50.1.2` |

These are incident values, not constants; Terraform outputs and current
Hetzner metadata are the source of truth for a deployment.

There are two distinct routing decisions for worker egress:

1. The worker's guest routing table sends its default traffic out `enp7s0` via
   the Hetzner private gateway. The worker Netplan file declares this guest
   route and marks the gateway on-link.
2. Hetzner's network route forwards `0.0.0.0/0` on the provider network to the
   control plane's private IP. The control plane then forwards and masquerades
   that traffic through its public interface.

The guest route and the Hetzner network route are not interchangeable. The
provider route cannot help if the worker has no route that sends packets to
the private gateway. Similarly, a guest route cannot help if the private NIC
has no address or is not operational.

The worker's observed DHCP address was `10.50.1.1/32`. With a `/32` address,
the guest does not get a normal connected `/24` route from the address prefix.
The worker configuration therefore explicitly declares the route via the
Hetzner gateway with `on-link: true`. Check the live route table when
troubleshooting; the address alone does not prove that the intended route or
DNS configuration is active.

## Why workers and control planes have different guest configuration

### Workers

Workers have no public IP. Their user-data writes
[`worker-user-data.yaml.tftpl`](./worker-user-data.yaml.tftpl), which creates
`/etc/netplan/60-hcloud-private-network.yaml` with:

- `dhcp4: true` on `enp7s0`, so the guest requests its private address;
- a default route via the provider-managed private gateway, with `on-link: true`;
- explicit DNS resolvers, because the private-network DHCP lease in this
  setup does not provide upstream DNS servers.

The template then runs `netplan generate` and `netplan apply`. This configuration
is primarily worker egress policy: worker traffic goes through the Hetzner
gateway and provider-side route to the control-plane NAT gateway. Hetzner
network membership alone should not be treated as a guarantee that this
guest-side default route or DNS policy exists.

The worker template currently does **not** invoke the cloud-init hotplug
handler. Workers were observed with `enp7s0` up and a dynamic private IPv4
address. The hotplug handler reapplies datasource network configuration and
is unnecessary on a worker that is already configured; it could interact with
the worker's explicit route and DNS policy.

Historical context: the worker Netplan policy was originally installed by
Ansible and was moved into Terraform user-data in commit `a79bfc9` as part of
the worker-egress-through-control-plane work. The previous Ansible version
also disabled `hc-net-ifup@<interface>` and suppressed DHCP-provided routes.
Those two settings are not present in the current Terraform template. If
unexpected DHCP routes or route conflicts are observed, this difference should
be reviewed rather than assuming the current template exactly matches the old
Ansible behavior.

### Control plane

The NAT control plane has both a public interface and the private `enp7s0`
interface. Its public default route must remain on the public NIC so NAT
traffic can leave through the Internet. The control-plane template therefore
does not install the worker's private default-route policy.

Instead, cloud-init's Hetzner datasource is expected to configure the
private interface from Hetzner network metadata. The control-plane
user-data in [`controlplane-user-data.yaml.tftpl`](./controlplane-user-data.yaml.tftpl)
replays the private NIC's hotplug event before running the NAT setup script.
The NAT script does not assign an IP or bring the interface up; it logs both
interface states and requires a global IPv4 address on the private interface
before configuring forwarding and NAT.

## Boot and network-configuration sequence

The sequence below distinguishes provider actions from guest actions.

1. **Terraform requests the provider resources.** The core-network module
   creates the network/subnet. Each `hcloud_server` resource attaches the
   server to that network and requests its private IP.
2. **Hetzner connects the virtual NIC.** The VM is presented with a network
   device and MAC address. The guest kernel enumerates it and Linux assigns a
   name such as `enp7s0`. Hetzner also makes network information available
   through its datasource/metadata and private-network DHCP.
3. **Early cloud-init networking runs.** Cloud-init queries its datasource and
   processes the network configuration it has at that point. On Ubuntu this
   commonly results in Netplan configuration and application through the
   configured renderer. The public `eth0` DHCP configuration worked on the
   affected control plane.
4. **Cloud-init processes user-data.** The `write_files` entries install the
   role-specific files. `runcmd` runs later, after the normal cloud-init
   configuration stages:
   - On workers, it generates/applies the explicit Netplan policy.
   - On the control plane, it invokes the network hotplug handler, then the
     NAT setup script.
5. **The guest kernel uses the resulting state.** An address must be present
   on the relevant NIC, the NIC must be up, and the guest route must select
   that NIC for the destination. Provider-side routing happens only after the
   packet leaves the guest.

Cloud-init can finish successfully even if its initial network configuration
contains only `eth0`: that may be a successful application of the configuration
it received, not proof that every Hetzner-attached NIC was configured.

## Control-plane incident and hotplug recovery

The following facts were observed during the control-plane incident:

- Hetzner Console showed the server attached to the private network.
- The private NIC was present in Linux as `enp7s0`, with the MAC later reported
  by Hetzner metadata.
- The initial `/var/lib/cloud/instance/network-config.json` contained only
  DHCP configuration for `eth0`.
- Cloud-init logged an HTTP 200 response of three bytes from the
  `private-networks` metadata endpoint at boot. The body was not retained, so
  its exact contents should not be inferred from its size alone.
- A later query of Hetzner metadata listed `enp7s0`'s MAC and private IP
  (`10.50.1.101` in that deployment).
- Before recovery, `enp7s0` was down and had no IPv4 address. Bringing the link
  administratively up alone produced `UP,LOWER_UP` but still left it without
  IPv4. A lookup for a worker address consequently selected the public
  `eth0` default route.
- Manually invoking the cloud-init hotplug handler successfully recovered the
  private-network configuration.

These observations establish that initial guest configuration was incomplete
and that a later hotplug replay worked. They do **not** establish whether the
virtual NIC itself arrived after cloud-init's initial query, whether the
metadata was temporarily incomplete, or whether the udev add event was missed.
Cloud-init documents that devices added while its udev rules are being
installed may miss normal hotplug processing; this is a plausible explanation,
not a proven reconstruction of the exact timing.

The control-plane user-data runs:

```sh
cloud-init devel hotplug-hook -s net handle --udevaction add -d enp7s0
```

The network hotplug handler refreshes datasource metadata for the hotplug
event, associates the device with refreshed network configuration by MAC
address, applies that network configuration, brings up the device, and updates
cloud-init's cache. Running this from `runcmd` replays the event after the
ordinary cloud-init stages, when the handler is available. The following NAT
script then checks that the private NIC has a global IPv4 address before
installing forwarding rules.

This is a targeted recovery for the observed control-plane problem; it does
not create or attach the Hetzner network and does not replace the worker
Netplan policy. The command is under `cloud-init devel`, so verify its
availability and behavior when changing the cloud-init image/version.

## NAT gateway setup

[`configure-private-egress-nat.sh`](./configure-private-egress-nat.sh) runs
after the control-plane hotplug command. It:

1. identifies the public interface from the guest's default route;
2. identifies a non-public interface whose name starts with `e` as the private
   interface (currently `enp7s0`);
3. logs administrative and operational status and fails if the private
   interface has no global IPv4 address;
4. enables IPv4 forwarding persistently using
   `/etc/sysctl.d/99-k8s-private-egress.conf`;
5. adds an idempotent `MASQUERADE` rule for the private network and forwarding
   rules for outbound and established return traffic; and
6. saves rules using `netfilter-persistent`.

The script deliberately does not configure the private NIC's address or
bring it up. Those are guest network-configuration responsibilities handled
before the script runs. On a first run, `iptables -C` can print “Bad rule”
when the rule does not yet exist; the following `iptables -A` is the intended
add-if-missing path.

## Troubleshooting checks

Run these on the affected guest:

```sh
cloud-init status --long
cat /var/lib/cloud/instance/network-config.json
ip -br link
ip -4 addr show dev enp7s0
ip -4 route
ip route get <private-peer-ip>
ip neigh show dev enp7s0
```

For cloud-init output and metadata timing, inspect:

```sh
grep -nE 'private-networks|hotplug|enp7s0|network-config' \
  /var/log/cloud-init.log /var/log/cloud-init-output.log
```

Interpret the results by layer:

- Hetzner Console attachment proves provider-side membership, not that Linux
  has an address or route.
- `UP`/`LOWER_UP` proves link state, not IPv4 configuration.
- An IPv4 address proves addressing, not that a route to the peer uses the
  private NIC. `ip route get` shows the route Linux will actually select.
- A completed cloud-init status does not by itself prove that the expected
  private-network entry was present in the initial datasource response.

No Terraform apply is performed by editing these templates. User-data is
consumed during cloud-init provisioning; review the Terraform plan and
reprovisioning behavior before expecting a change to affect existing servers.
