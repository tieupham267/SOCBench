output "lab_id" {
  value = var.lab_id
}

output "tenancy_mode" {
  value = var.tenancy_mode
}

output "network_cidr" {
  value = local.network_cidr
}

output "wazuh_ip" {
  value = local.ips.wazuh
}

output "win_ep_ip" {
  value = local.ips.win_ep
}

output "lin_ep_ip" {
  value = local.ips.lin_ep
}

output "kali_ip" {
  value = local.ips.kali
}

output "inventory_path" {
  value = local_file.inventory.filename
}

output "ssh_kali_command" {
  description = "Lệnh SSH vào Kali để chạy bootstrap + Ansible"
  value       = "ssh kali@${local.ips.kali} -i ${var.ssh_private_key_path}"
}

output "wazuh_dashboard_url" {
  description = "Wazuh Dashboard URL (sau khi Ansible cấu hình xong)"
  value       = "https://${local.ips.wazuh}"
}

output "caldera_ui_url" {
  value = "http://${local.ips.kali}:8888"
}
