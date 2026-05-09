# Build template Kali rolling cho XCP-ng
# Output: template "socbench-kali-rolling" với Caldera + Ansible + Python deps pre-cài

packer {
  required_plugins {
    xenserver = {
      version = ">= 0.6.0"
      source  = "github.com/ddelnano/xenserver"
    }
  }
}

source "xenserver-iso" "kali" {
  remote_host     = replace(replace(var.xo_url, "wss://", ""), "/api/", "")
  remote_username = var.xo_username
  remote_password = var.xo_password

  iso_url        = var.kali_iso_path
  iso_checksum   = "none"
  sr_iso_name    = var.iso_sr
  sr_name        = var.vm_sr
  tools_iso_name = "guest-tools.iso"

  vm_name        = "socbench-kali-rolling"
  vm_description = "SOCBench attacker — Caldera + Ansible. Built ${formatdate("YYYY-MM-DD", timestamp())}."
  vm_memory      = 4096
  disk_size      = 30720
  vcpus_max      = 2
  network_names  = [var.network_id]
  clone_template = "Debian Bookworm 12"

  # Kali preseed qua HTTP
  http_directory = "http/kali"
  boot_command = [
    "<esc><wait>",
    "auto url=http://{{.HTTPIP}}:{{.HTTPPort}}/preseed.cfg ",
    "language=en country=US locale=en_US.UTF-8 keymap=us ",
    "hostname=socbench-kali domain=lab.local ",
    "<enter>"
  ]
  boot_wait = "5s"

  ssh_username = "kali"
  ssh_password = "kali"
  ssh_timeout  = "30m"

  shutdown_command = "sudo shutdown -P now"
  keep_vm          = "always"
}

build {
  name    = "kali-rolling"
  sources = ["source.xenserver-iso.kali"]

  # Inject SSH key
  provisioner "shell" {
    inline = [
      "mkdir -p /home/kali/.ssh",
      "echo '${var.ssh_public_key}' >> /home/kali/.ssh/authorized_keys",
      "chmod 600 /home/kali/.ssh/authorized_keys",
      "chown -R kali:kali /home/kali/.ssh"
    ]
  }

  # Cài Ansible + Python deps + Caldera (skip nếu Caldera role tự handle)
  provisioner "shell" {
    inline = [
      "sudo apt-get update -qq",
      "sudo apt-get install -y -qq ansible python3-pip jq make sshpass",
      "pip3 install --user --break-system-packages pywinrm pyyaml requests urllib3",
      "sudo apt-get clean",
      "sudo rm -rf /tmp/* /var/tmp/*"
    ]
  }
}
