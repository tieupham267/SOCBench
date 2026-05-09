# Input variables cho SOCBench XCP-ng Terraform module

# ─── XO connection ──────────────────────────────────────────────
variable "xoa_url" {
  description = "Xen Orchestra WebSocket URL (vd. wss://xo.example.com/api/)"
  type        = string
}

variable "xoa_username" {
  description = "Username để login XO. Để trống nếu dùng xoa_token."
  type        = string
  default     = ""
}

variable "xoa_password" {
  description = "Password XO. Set qua TF_VAR_xoa_password env var, không hardcode."
  type        = string
  default     = ""
  sensitive   = true
}

variable "xoa_token" {
  description = "API token XO (alternative cho username/password). Set qua TF_VAR_xoa_token env."
  type        = string
  default     = ""
  sensitive   = true
}

variable "xoa_insecure" {
  description = "Skip TLS verification (chỉ dev/internal CA)."
  type        = bool
  default     = false
}

# ─── Pool / placement ───────────────────────────────────────────
variable "xcpng_pool" {
  description = "Tên hoặc UUID của XCP-ng pool đích"
  type        = string
}

# ─── Lab identification ─────────────────────────────────────────
variable "lab_id" {
  description = "Identifier duy nhất cho lab (vd. 'alice', 'workshop-2026q2'). Dùng làm prefix tên VM và VLAN."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{1,32}$", var.lab_id))
    error_message = "lab_id phải lowercase + số + dấu '-', tối đa 32 ký tự."
  }
}

variable "tenancy_mode" {
  description = "'per-analyst' (VLAN riêng, CIDR riêng) hoặc 'shared' (192.168.56.0/24 giống local)"
  type        = string
  default     = "per-analyst"

  validation {
    condition     = contains(["per-analyst", "shared"], var.tenancy_mode)
    error_message = "tenancy_mode phải là 'per-analyst' hoặc 'shared'."
  }
}

variable "lab_subnet_octet" {
  description = "Octet thứ 2 của CIDR cho per-analyst mode (10.<octet>.0.0/24 với Alice=10, Bob=20, ...). Bỏ qua khi shared mode."
  type        = number
  default     = 10

  validation {
    condition     = var.lab_subnet_octet >= 1 && var.lab_subnet_octet <= 254
    error_message = "lab_subnet_octet phải trong [1, 254]."
  }
}

# ─── Templates ──────────────────────────────────────────────────
variable "template_ubuntu" {
  description = "Tên template Ubuntu đã build bằng Packer"
  type        = string
  default     = "socbench-ubuntu-2204"
}

variable "template_windows" {
  description = "Tên template Windows đã build bằng Packer"
  type        = string
  default     = "socbench-windows-10"
}

variable "template_kali" {
  description = "Tên template Kali đã build bằng Packer"
  type        = string
  default     = "socbench-kali-rolling"
}

# ─── VM resources ───────────────────────────────────────────────
variable "wazuh_cpus" {
  type    = number
  default = 4
}

variable "wazuh_memory_gb" {
  type    = number
  default = 8
}

variable "endpoint_cpus" {
  type    = number
  default = 2
}

variable "endpoint_memory_gb" {
  type    = number
  default = 4
}

variable "kali_cpus" {
  type    = number
  default = 2
}

variable "kali_memory_gb" {
  type    = number
  default = 4
}

# ─── Networking ─────────────────────────────────────────────────
variable "uplink_network_id" {
  description = "UUID của parent network (vd. management network) cho VLAN mới attach. Bỏ qua nếu reuse network có sẵn."
  type        = string
  default     = ""
}

variable "existing_network_id" {
  description = "UUID network đã có sẵn (nếu không muốn Terraform tạo VLAN mới). Set rỗng để tạo mới."
  type        = string
  default     = ""
}

# ─── SSH ────────────────────────────────────────────────────────
variable "ssh_public_key" {
  description = "SSH public key inject vào tất cả VM (qua cloud-init). Dùng cho ops engineer + Ansible từ Kali."
  type        = string
}

variable "ssh_private_key_path" {
  description = "Path tới SSH private key (host của ops engineer) — dùng để render inventory.yml"
  type        = string
}
