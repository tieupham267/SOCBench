# Shared variables cho Packer XCP-ng builds
# Set qua env (PKR_VAR_*) hoặc auto.pkrvars.hcl (gitignored)

variable "xo_url" {
  type        = string
  description = "Xen Orchestra WebSocket URL (vd. wss://xo.example.com/api/)"
}

variable "xo_username" {
  type    = string
  default = ""
}

variable "xo_password" {
  type      = string
  default   = ""
  sensitive = true
}

variable "xo_token" {
  type      = string
  default   = ""
  sensitive = true
}

variable "xcpng_pool" {
  type        = string
  description = "Tên hoặc UUID pool đích"
}

variable "iso_sr" {
  type        = string
  description = "ISO storage repository UUID"
}

variable "vm_sr" {
  type        = string
  description = "VM storage repository UUID (đích cho VM trong khi build)"
}

variable "network_id" {
  type        = string
  description = "Network UUID cho VM trong build (cần Internet để apt/choco install)"
}

# ─── ISO sources ────────────────────────────────────────────────
variable "ubuntu_iso_path" {
  type        = string
  description = "Path/UUID ISO Ubuntu 22.04 server trong ISO SR"
  default     = "ubuntu-22.04-live-server-amd64.iso"
}

variable "windows_iso_path" {
  type        = string
  description = "Path/UUID ISO Windows 10 evaluation"
  default     = "Win10_22H2_English_x64v1.iso"
}

variable "kali_iso_path" {
  type        = string
  description = "Path/UUID ISO Kali Linux installer"
  default     = "kali-linux-2024.4-installer-amd64.iso"
}

# ─── SSH credentials cho post-boot provisioning ────────────────
variable "ssh_public_key" {
  type        = string
  description = "SSH public key inject vào image (cloud-init)"
}

variable "build_ssh_username" {
  type    = string
  default = "ubuntu"
}

variable "build_ssh_password" {
  type      = string
  default   = "ubuntu"
  sensitive = true
}
