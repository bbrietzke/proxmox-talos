# Talos-on-Proxmox helper targets. Run `make` or `make help` for the list.

VAR_FILE    ?= values.tfvars
TF          ?= terraform
TF_VARS     := -var-file=$(VAR_FILE)
TALOSCONFIG ?= $(CURDIR)/talosconfig
KUBECONFIG  ?= $(CURDIR)/kubeconfig

# AUTO_APPROVE=1 skips the interactive "yes" prompt (needed when there is no TTY,
# e.g. running via `! make apply` inside Claude Code or in CI).
ifeq ($(AUTO_APPROVE),1)
  APPROVE := -auto-approve
endif

export TALOSCONFIG KUBECONFIG

.DEFAULT_GOAL := help
.PHONY: help init fmt validate plan apply destroy configs talosconfig kubeconfig \
        nodes schematic upgrade-plan upgrade upgrade-k8s health dashboard clean

help: ## Show this help
	@awk 'BEGIN{FS=":.*## "} /^[a-zA-Z0-9_-]+:.*## /{printf "  \033[36m%-14s\033[0m %s\n",$$1,$$2}' $(MAKEFILE_LIST)

## --- Terraform -------------------------------------------------------------

init: ## terraform init (upgrade providers within constraints)
	$(TF) init -upgrade

fmt: ## Format all .tf files
	$(TF) fmt -recursive

validate: fmt ## Format + validate configuration
	$(TF) validate

plan: ## Show planned changes (writes ./tfplan)
	$(TF) plan $(TF_VARS) -out=tfplan

apply: ## Apply changes, then write talosconfig/kubeconfig (AUTO_APPROVE=1 to skip prompt)
	$(TF) apply $(TF_VARS) $(APPROVE)
	@$(MAKE) --no-print-directory configs

destroy: ## Destroy the cluster and VMs (always prompts)
	$(TF) destroy $(TF_VARS)

## --- Cluster access --------------------------------------------------------

configs: talosconfig kubeconfig ## Write both talosconfig and kubeconfig

talosconfig: ## Write ./talosconfig from Terraform output
	@$(TF) output -raw talosconfig > $(TALOSCONFIG) && chmod 600 $(TALOSCONFIG)
	@echo "wrote $(TALOSCONFIG)  (export TALOSCONFIG=$(TALOSCONFIG))"

kubeconfig: ## Write ./kubeconfig from Terraform output
	@$(TF) output -raw kubeconfig > $(KUBECONFIG) && chmod 600 $(KUBECONFIG)
	@echo "wrote $(KUBECONFIG)  (export KUBECONFIG=$(KUBECONFIG))"

kubeconfig-merge: talosconfig ## Merge cluster into ~/.kube/config (replaces stale entry, sets context)
	talosctl -n $$($(TF) output -json controlplane_ips | jq -r '.[0]') kubeconfig $(HOME)/.kube/config --merge --force
	KUBECONFIG=$(HOME)/.kube/config kubectl config use-context admin@$$($(TF) output -raw cluster_name)

nodes: ## Show node IPs and Proxmox host placement
	@$(TF) output -json node_hosts | jq -r 'to_entries[] | "\(.key)\t\(.value)"' > .hosts.tmp
	@$(TF) output -json node_ips   | jq -r 'to_entries[] | "\(.key)\t\(.value)"' > .ips.tmp
	@printf "%-30s %-8s %s\n" NODE HOST IP; join -t "$$(printf '\t')" .hosts.tmp .ips.tmp | awk -F'\t' '{printf "%-30s %-8s %s\n",$$1,$$2,$$3}'
	@rm -f .hosts.tmp .ips.tmp

schematic: ## Show schematic ID and installer image
	@echo "schematic: $$($(TF) output -raw schematic_id)"
	@echo "installer: $$($(TF) output -raw installer_image)"

health: talosconfig ## Run talosctl cluster health check
	talosctl -n $$($(TF) output -json controlplane_ips | jq -r '.[0]') health

dashboard: talosconfig ## Open the talosctl dashboard on all nodes
	talosctl -n $$($(TF) output -json node_ips | jq -r '[.[]] | join(",")') dashboard

## --- Upgrades --------------------------------------------------------------

upgrade-plan: talosconfig ## Show which nodes would be upgraded (no changes)
	DRY_RUN=1 ./scripts/upgrade.sh

upgrade: talosconfig ## Rolling Talos upgrade to installer_image (NODES="ip ..." FORCE=1 optional)
	./scripts/upgrade.sh

upgrade-k8s: talosconfig ## Upgrade Kubernetes: make upgrade-k8s K8S_VERSION=1.xx.y
	@test -n "$(K8S_VERSION)" || (echo "K8S_VERSION is required" && exit 1)
	talosctl -n $$($(TF) output -json controlplane_ips | jq -r '.[0]') upgrade-k8s --to $(K8S_VERSION)

clean: ## Remove generated plan and client configs
	rm -f tfplan $(TALOSCONFIG) $(KUBECONFIG)
