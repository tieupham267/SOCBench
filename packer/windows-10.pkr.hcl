# Build template Windows 10 cho XCP-ng
# Output: template "socbench-windows-10" với WinRM enabled, Sysmon, ART pre-cài

packer {
  required_plugins {
    xenserver = {
      version = ">= 0.6.0"
      source  = "github.com/ddelnano/xenserver"
    }
  }
}

source "xenserver-iso" "windows" {
  # ─── Connection ──────────────────────────────────────────
  remote_host     = replace(replace(var.xo_url, "wss://", ""), "/api/", "")
  remote_username = var.xo_username
  remote_password = var.xo_password

  # ─── ISO + autounattend ──────────────────────────────────
  iso_url      = var.windows_iso_path
  iso_checksum = "none"
  sr_iso_name  = var.iso_sr
  sr_name      = var.vm_sr

  # autounattend.xml mount qua floppy/secondary ISO
  floppy_files = ["http/windows/autounattend.xml"]

  # ─── VM specs cho build ──────────────────────────────────
  vm_name        = "socbench-windows-10"
  vm_description = "SOCBench Windows endpoint — Sysmon + ART. Built ${formatdate("YYYY-MM-DD", timestamp())}."
  vm_memory      = 4096
  disk_size      = 40960
  vcpus_max      = 2
  network_names  = [var.network_id]
  clone_template = "Windows 10 (64-bit)"

  # ─── WinRM cho post-boot ──────────────────────────────────
  communicator   = "winrm"
  winrm_username = "Administrator"
  winrm_password = "vagrant"   # Match autounattend.xml; rotate sau qua Ansible
  winrm_timeout  = "2h"
  winrm_use_ssl  = false
  winrm_insecure = true

  # ─── Output ──────────────────────────────────────────────
  shutdown_command = "shutdown /s /t 10 /f /d p:4:1 /c \"Packer Shutdown\""
  keep_vm          = "always"
}

build {
  name    = "windows-10"
  sources = ["source.xenserver-iso.windows"]

  # Cài Sysmon, ART, set WinRM persistent (chạy qua winrm)
  provisioner "powershell" {
    scripts = [
      "scripts/win/01-prep.ps1",
      "scripts/win/02-install-sysmon.ps1",
      "scripts/win/03-install-art.ps1",
      "scripts/win/04-cleanup.ps1"
    ]
  }
}
