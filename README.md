# proxmox-talos: the olympians cluster's VMs and Talos

Terraform that builds the **olympians** Kubernetes cluster as Talos Linux VMs on the Proxmox
cluster (pve0, pve1, pve2), then configures and bootstraps Talos. Everything that runs *on* the
cluster lives in [kube-olympians](https://github.com/bbrietzke/kube-olympians) (Makefiles) and
the olympians/gitops repo (Argo CD). A full rebuild is described in kube-olympians `REBUILD.md`.

| What | Value |
| --- | --- |
| Nodes | 1 control plane (`cp-01`, pve0) and 2 workers (round-robin across hosts), named `olympians-<cp\|worker>-<6 hex>` |
| VMs | Full clones of template **9999** (on pve0, built by Terraform in `template.tf`) onto **`pool-ssd`** (shared Ceph RBD). `template_disk_size` (64 GB) is the nodes' disk size; Talos's EPHEMERAL partition fills it |
| Image | Talos v1.14.7 `nocloud`, Image Factory schematic from `talos_extensions` (qemu-guest-agent, iscsi-tools, nfs-utils, gvisor). The same schematic is in the template's disk and the installer image |
| Network | DHCP node IPs on `vmbr0`; API VIP **192.168.3.49** (`https://192.168.3.49:6443`), floated by Talos between control planes |
| Kubernetes | v1.37.2 (`kubernetes_version`); no flannel and no kube-proxy (Cilium replaces both, from kube-olympians); pod CIDR `10.254.0.0/20`, service CIDR `172.16.0.0/23`, which kube-olympians depends on |

## Files
| File | What |
| --- | --- |
| `vms.tf` | The VMs: naming, host placement, clone, CPU/memory, start order |
| `talos.tf` | Machine secrets, machine configs (+ patches: no flannel/kube-proxy, VIP, CIDRs), config apply, bootstrap, kubeconfig |
| `image.tf` | Image Factory schematic and installer image (install disk `/dev/sda`) |
| `template.tf` | Downloads the schematic's nocloud qcow2 to pve0 `local` and builds the template the nodes clone; rebuilt whenever the schematic or Talos version changes |
| `variables.tf` | Everything settable; `values.tfvars` (git-ignored) sets them for olympians |
| `scripts/upgrade.sh` | Rolling Talos upgrade, used by `make upgrade` |

## Usage
```sh
cp values.tfvars.example values.tfvars   # then fill in proxmox_api_token
make init
make plan          # always read it: see "Gotchas"
make apply         # AUTO_APPROVE=1 to skip the prompt
make kubeconfig-merge   # context admin@olympians in ~/.kube/config (kube-olympians targets use it)
make nodes         # VM, host and IP of each node
make health
```
`make apply` writes `talosconfig` and `kubeconfig` here (git-ignored). Use
`export TALOSCONFIG=$PWD/talosconfig`; `~/.talos/config` may hold stale node IPs.

## Day two
- **Talos upgrade / extension change:** set `talos_version` or `talos_extensions`, `make apply` (rebuilds the template, so new nodes get it; existing nodes ignore template changes), `make upgrade-plan`, then `make upgrade`. Bump kube-olympians/gitops `components/karpenter/base/proxmox-template.yaml` to the same image.
- **Kubernetes upgrade:** `make upgrade-k8s K8S_VERSION=1.xx.y`, then set `kubernetes_version` to match (new nodes would join older otherwise) and the kubelet image in gitops `components/karpenter/base/talos-user-data.yaml`.
- **Replacing workers** (e.g. after raising `template_disk_size`; done 2026-12-02): raise `worker_count` by the number of new workers, pin them with `node_host_overrides`, `make apply`, then in kube-olympians `make worker-roles`. Cordon and drain the old nodes, add their keys to `retired_workers`, `make apply`, and `kubectl delete node` them. Retired keys keep the other nodes' numbers, names and hosts (placement counts retired workers), so nothing gets live-migrated.
- **Burst capacity** isn't here: Karpenter (gitops `components/karpenter`) clones its own templates (VMs 1000–1002).

## Gotchas
- **New nodes get what the template holds, not what the installer image says.** Talos boots the cloned disk as is; `installer.image` is used only by `talosctl upgrade`. Until 2026-12-07 VM 9999 was a hand-built template (qemu-guest-agent only; Terraform now builds it under the same ID), so replaced workers came up without the other extensions.
- **Hand changes in Proxmox drift.** On 2026-12-02 the control plane had been resized by hand to 2 cores / 8 GiB while `values.tfvars` said 1 / 4 GiB, so the next apply would have shrunk it. Change sizes here, or copy hand changes back into `values.tfvars` before applying.
- **State is in RustFS, not on this laptop** (since 2026-12-07): `s3://terraform-state/proxmox-talos/terraform.tfstate` at `https://s3.faultycloud.world` (HAProxy in front of rust00), with credentials from the `homelab` AWS profile and a `.tflock` lock object. It holds the cluster's Talos PKI and join tokens: keep the bucket private and back up rust00. Without it you can still run the cluster (talosconfig, kubeconfig), but not add nodes or apply config through Terraform. Don't keep the state in the cluster's own RustFS (`ate-system`): a rebuild would need it. HAProxy must serve the full certificate chain (certificate + SSL2BUY intermediate), or Terraform can't verify the endpoint; re-add the intermediate on renewal.
- **Changing the pod or service CIDRs means a rebuild** (node podCIDRs and service IPs such as CoreDNS's are fixed at creation).
- `kubernetes_version` is in the generated configs of **every** node: changing it re-applies config to all of them. Do it only to match what `make upgrade-k8s` already set.
