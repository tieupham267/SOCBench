# Build template Ubuntu 22.04 server cho XCP-ng
# Output: template "socbench-ubuntu-2204" trong pool — dùng cho Wazuh manager + Linux endpoint

packer {
  required_plugins {
    xenserver = {
      version = ">= 0.6.0"
      source  = "github.com/ddelnano/xenserver"
    }
  }
}

source "xenserver-iso" "ubuntu" {
  # ─── Connection ──────────────────────────────────────────
  remote_host     = replace(replace(var.xo_url, "wss://", ""), "/api/", "")
  remote_username = var.xo_username
  remote_password = var.xo_password

  # ─── ISO + boot ──────────────────────────────────────────
  iso_url          = var.ubuntu_iso_path
  iso_checksum     = "none"   # Set proper SHA256 cho production
  sr_iso_name      = var.iso_sr
  sr_name          = var.vm_sr
  tools_iso_name   = "guest-tools.iso"

  # ─── VM specs cho build ──────────────────────────────────
  vm_name          = "socbench-ubuntu-2204"
  vm_description   = "SOCBench base — Ubuntu 22.04 cloud-init enabled. Built ${formatdate("YYYY-MM-DD", timestamp())}."
  vm_memory        = 2048
  disk_size        = 20480
  vcpus_max        = 2
  network_names    = [var.network_id]
  clone_template   = "Ubuntu Jammy Jellyfish 22.04"

  # ─── Boot — autoinstall qua HTTP server của Packer ──────
  http_directory = "http/ubuntu"
  boot_command = [
    "<esc><esc><esc><esc>e<wait>",
    "<del><del><del><del><del><del><del><del>",
    "<del><del><del><del><del><del><del><del>",
    "<del><del><del><del><del><del><del><del>",
    "linux /casper/vmlinuz --- autoinstall ds='nocloud-net;s=http://{{.HTTPIP}}:{{.HTTPPort}}/' ",
    "<enter><wait>",
    "initrd /casper/initrd<enter><wait>",
    "boot<enter>"
  ]
  boot_wait = "5s"

  # ─── SSH cho post-boot provisioning ──────────────────────
  ssh_username = var.build_ssh_username
  ssh_password = var.build_ssh_password
  ssh_timeout  = "30m"

  # ─── Output template ─────────────────────────────────────
  output_directory = "output-ubuntu"
  shutdown_command = "sudo shutdown -P now"
  keep_vm          = "always"   # Convert VM thành template sau khi build xong
}

build {
  name    = "ubuntu-2204"
  sources = ["source.xenserver-iso.ubuntu"]

  # Inject SSH key
  provisioner "shell" {
    inline = [
      "mkdir -p /home/${var.build_ssh_username}/.ssh",
      "echo '${var.ssh_public_key}' >> /home/${var.build_ssh_username}/.ssh/authorized_keys",
      "chmod 600 /home/${var.build_ssh_username}/.ssh/authorized_keys",
      "chown -R ${var.build_ssh_username}:${var.build_ssh_username} /home/${var.build_ssh_username}/.ssh"
    ]
  }

  # Cài cloud-init nếu chưa có + cleanup cho template
  provisioner "shell" {
    inline = [
      "sudo apt-get update -qq",
      "sudo apt-get install -y -qq cloud-init",
      "sudo cloud-init clean --logs",
      "sudo apt-get clean",
      "sudo rm -rf /tmp/* /var/tmp/*",
      "sudo truncate -s 0 /etc/machine-id",
      "sudo rm -f /var/lib/dbus/machine-id",
      "sudo ln -s /etc/machine-id /var/lib/dbus/machine-id"
    ]
  }
}
