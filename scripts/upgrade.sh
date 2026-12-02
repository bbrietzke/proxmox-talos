#!/usr/bin/env bash
# Rolling Talos upgrade driven by Terraform outputs.
#
# Upgrades control planes first, then workers, one node at a time, waiting for the
# cluster to report healthy between nodes. A node is skipped when it is already
# running the target Talos version AND schematic, so this is safe to re-run.
#
# Env:
#   TALOSCONFIG  talosconfig to use (required)
#   NODES        optional space-separated IP list to limit the upgrade to
#   FORCE=1      upgrade even if the node already matches
#   DRY_RUN=1    print what would happen without upgrading
set -euo pipefail

: "${TALOSCONFIG:?TALOSCONFIG must be set}"
export TALOSCONFIG

tf_out() { terraform output -json "$1"; }

IMAGE=$(tf_out installer_image | jq -r .)
VERSION=$(tf_out talos_version | jq -r .)
SCHEMATIC=$(tf_out schematic_id | jq -r .)
CP_IPS=$(tf_out controlplane_ips | jq -r '.[]')
WORKER_IPS=$(tf_out worker_ips | jq -r '.[]')
ENDPOINT=$(echo "$CP_IPS" | head -n1)

TARGETS="${NODES:-$CP_IPS $WORKER_IPS}"

echo "Target image: $IMAGE"
echo

current_version() {
  talosctl -n "$1" version 2>/dev/null | awk '/^Server:/{s=1} s && /Tag:/{print $2; exit}'
}

current_schematic() {
  talosctl -n "$1" get extensions -o json 2>/dev/null \
    | jq -r 'select(.spec.metadata.name == "schematic") | .spec.metadata.version' | head -n1
}

for node in $TARGETS; do
  ver=$(current_version "$node" || true)
  sch=$(current_schematic "$node" || true)
  echo "==> $node  running: ${ver:-?} / ${sch:-<none>}"

  if [[ "${FORCE:-0}" != "1" && "$ver" == "$VERSION" && "$sch" == "$SCHEMATIC" ]]; then
    echo "    up to date, skipping"
    continue
  fi

  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    echo "    would upgrade to $IMAGE"
    continue
  fi

  talosctl -n "$node" upgrade --image "$IMAGE" --wait --timeout 20m
  echo "    waiting for cluster health..."
  talosctl -n "$ENDPOINT" health --wait-timeout 15m
done

echo
echo "Done."
