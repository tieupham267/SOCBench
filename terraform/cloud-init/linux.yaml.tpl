#cloud-config
# Cloud-init cho Linux VM (Ubuntu / Kali) trên XCP-ng
# Render bởi Terraform với SSH public key của ops engineer.

users:
  - default
  - name: ubuntu
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - ${ssh_public_key}
  - name: kali
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - ${ssh_public_key}

ssh_pwauth: false
disable_root: true

package_update: true
package_upgrade: false   # Skip để build nhanh; Ansible tự handle

packages:
  - python3
  - openssh-client
  - curl

runcmd:
  - timedatectl set-timezone UTC
