# SOCBench — XCP-ng provisioning via Xen Orchestra
# Tạo 4 VM (Wazuh, Win endpoint, Lin endpoint, Kali) trong 1 lab.
# Hỗ trợ per-analyst (VLAN riêng) hoặc shared (network có sẵn).

terraform {
  required_version = ">= 1.6"
  required_providers {
    xenorchestra = {
      source  = "vatesfr/xenorchestra"
      version = "~> 0.31"
    }
  }
}

provider "xenorchestra" {
  url      = var.xoa_url
  username = var.xoa_username
  password = var.xoa_password
  token    = var.xoa_token
  insecure = var.xoa_insecure
}

# ─── Pool / template lookups ────────────────────────────────────
data "xenorchestra_pool" "target" {
  name_label = var.xcpng_pool
}

data "xenorchestra_template" "ubuntu" {
  name_label = var.template_ubuntu
  pool_id    = data.xenorchestra_pool.target.id
}

data "xenorchestra_template" "windows" {
  name_label = var.template_windows
  pool_id    = data.xenorchestra_pool.target.id
}

data "xenorchestra_template" "kali" {
  name_label = var.template_kali
  pool_id    = data.xenorchestra_pool.target.id
}

# ─── Network: tạo mới hoặc reuse ────────────────────────────────
resource "xenorchestra_network" "lab" {
  count = local.create_network ? 1 : 0

  name_label = local.network_name
  pool_id    = data.xenorchestra_pool.target.id
  pif_id     = var.uplink_network_id   # PIF UUID nếu cần VLAN external; rỗng = internal
}

# ─── Cloud-init: render user-data per VM ────────────────────────
locals {
  cloud_init_linux = templatefile("${path.module}/cloud-init/linux.yaml.tpl", {
    ssh_public_key = var.ssh_public_key
  })

  # Windows dùng autounattend.xml đã embed trong template Packer; chỉ cần set hostname.
}

# ─── Wazuh All-in-One Manager ───────────────────────────────────
resource "xenorchestra_vm" "wazuh" {
  name_label    = local.vm_names.wazuh
  template      = data.xenorchestra_template.ubuntu.id
  cpus          = var.wazuh_cpus
  memory_max    = var.wazuh_memory_gb * 1024 * 1024 * 1024
  hostname      = local.vm_names.wazuh
  cloud_config  = local.cloud_init_linux

  network {
    network_id = local.network_id
    ipv4_addresses = ["${local.ips.wazuh}/24"]
  }

  tags = ["socbench", "lab-${var.lab_id}", "role-wazuh"]
}

# ─── Linux Endpoint ─────────────────────────────────────────────
resource "xenorchestra_vm" "lin_ep" {
  name_label   = local.vm_names.lin_ep
  template     = data.xenorchestra_template.ubuntu.id
  cpus         = var.endpoint_cpus
  memory_max   = var.endpoint_memory_gb * 1024 * 1024 * 1024
  hostname     = local.vm_names.lin_ep
  cloud_config = local.cloud_init_linux

  network {
    network_id     = local.network_id
    ipv4_addresses = ["${local.ips.lin_ep}/24"]
  }

  tags = ["socbench", "lab-${var.lab_id}", "role-linux-endpoint"]
}

# ─── Windows Endpoint ───────────────────────────────────────────
# Windows không dùng cloud-init giống Linux. Hostname + IP set qua
# autounattend.xml trong Packer template + post-deploy script trong Ansible.
resource "xenorchestra_vm" "win_ep" {
  name_label = local.vm_names.win_ep
  template   = data.xenorchestra_template.windows.id
  cpus       = var.endpoint_cpus
  memory_max = var.endpoint_memory_gb * 1024 * 1024 * 1024

  network {
    network_id = local.network_id
    # Windows static IP set qua Ansible role windows-endpoint sau khi boot
  }

  tags = ["socbench", "lab-${var.lab_id}", "role-windows-endpoint"]
}

# ─── Kali Attacker (Caldera + Ansible control) ──────────────────
resource "xenorchestra_vm" "kali" {
  name_label   = local.vm_names.kali
  template     = data.xenorchestra_template.kali.id
  cpus         = var.kali_cpus
  memory_max   = var.kali_memory_gb * 1024 * 1024 * 1024
  hostname     = local.vm_names.kali
  cloud_config = local.cloud_init_linux

  network {
    network_id     = local.network_id
    ipv4_addresses = ["${local.ips.kali}/24"]
  }

  tags = ["socbench", "lab-${var.lab_id}", "role-kali-attacker"]
}

# ─── Render Ansible inventory ───────────────────────────────────
resource "local_file" "inventory" {
  filename = "${path.module}/inventory-${var.lab_id}.yml"
  content = templatefile("${path.module}/inventory.tpl", {
    wazuh_ip            = local.ips.wazuh
    lin_ep_ip           = local.ips.lin_ep
    win_ep_ip           = local.ips.win_ep
    kali_ip             = local.ips.kali
    ssh_private_key_path = var.ssh_private_key_path
  })
}
