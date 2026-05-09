# Computed locals — naming convention, network calc, host map
locals {
  # ─── Naming ──────────────────────────────────────────────────
  # Per-analyst: vm-name-<lab_id>; Shared: vm-name (giống local Vagrant)
  vm_suffix = var.tenancy_mode == "per-analyst" ? "-${var.lab_id}" : ""

  vm_names = {
    wazuh    = "wazuh-aio${local.vm_suffix}"
    win_ep   = "win-ep-01${local.vm_suffix}"
    lin_ep   = "lin-ep-01${local.vm_suffix}"
    kali     = "kali-attacker${local.vm_suffix}"
  }

  # ─── Network CIDR ────────────────────────────────────────────
  # Per-analyst: 10.<octet>.0.0/24 (default octet=10 → 10.10.0.0/24)
  # Shared: 192.168.56.0/24 (giống local Vagrant để inject schedules tái dùng)
  network_cidr = var.tenancy_mode == "shared" ? "192.168.56.0/24" : "10.${var.lab_subnet_octet}.0.0/24"
  network_prefix = var.tenancy_mode == "shared" ? "192.168.56" : "10.${var.lab_subnet_octet}.0"

  # Static IPs — mapping đồng bộ với inject schedules ở scripts/injects/
  ips = {
    wazuh  = "${local.network_prefix}.10"
    win_ep = "${local.network_prefix}.20"
    lin_ep = "${local.network_prefix}.21"
    kali   = "${local.network_prefix}.30"
  }

  network_name = var.tenancy_mode == "per-analyst" ? "socbench-${var.lab_id}" : "socbench-shared"

  # Decide có tạo network mới hay reuse
  create_network = var.existing_network_id == ""
  network_id     = local.create_network ? xenorchestra_network.lab[0].id : var.existing_network_id
}
