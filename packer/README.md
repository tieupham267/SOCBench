# Packer recipes — SOCBench XCP-ng templates

Build 3 VM template trên XCP-ng pool, dùng làm base cho [`../terraform/`](../terraform/) provision lab. Đây là **one-time setup** — sau khi có template, Terraform clone từ template trong vài phút.

> Path **team deployment**. Xem [docs/INSTALL-XCPNG.md](../docs/INSTALL-XCPNG.md) cho full flow.

## Templates output

| File | Output template | Mục đích |
|---|---|---|
| `ubuntu-2204.pkr.hcl` | `socbench-ubuntu-2204` | Wazuh manager + Linux endpoint base |
| `windows-10.pkr.hcl` | `socbench-windows-10` | Windows endpoint với Sysmon + ART pre-cài |
| `kali-rolling.pkr.hcl` | `socbench-kali-rolling` | Attacker + Caldera + Ansible control |

## Prerequisites

- Packer 1.10+
- Plugin `github.com/ddelnano/xenserver` (auto-install qua `packer init`)
- XCP-ng pool reachable + Xen Orchestra credentials
- ISO uploaded vào ISO SR:
  - `ubuntu-22.04-live-server-amd64.iso` — <https://releases.ubuntu.com/22.04/>
  - `Win10_22H2_*_x64.iso` — eval từ <https://www.microsoft.com/en-us/evalcenter/>
  - `kali-linux-*-installer-amd64.iso` — <https://www.kali.org/get-kali/>

## Configure

Tạo `auto.pkrvars.hcl` (gitignored) hoặc dùng env vars `PKR_VAR_*`:

```hcl
xo_url      = "wss://xo.example.com/api/"
xo_username = "ops@example.com"
xo_password = "..."

xcpng_pool = "lab-pool-01"
iso_sr     = "uuid-of-iso-sr"
vm_sr      = "uuid-of-vm-sr"
network_id = "uuid-of-build-network"   # cần Internet

ssh_public_key = "ssh-ed25519 AAAAC3..."
```

## Build

```bash
packer init .

# Build từng template (recommended để debug từng cái)
packer build ubuntu-2204.pkr.hcl     # ~15 min
packer build kali-rolling.pkr.hcl    # ~20 min
packer build windows-10.pkr.hcl      # ~40 min

# Hoặc build tất cả song song (tốn RAM)
packer build .
```

## Verify trong XO UI

Vào XO → **Templates** → expect 3 entry mới:

- `socbench-ubuntu-2204`
- `socbench-windows-10`
- `socbench-kali-rolling`

## Re-build

Chạy lại `packer build <file>.pkr.hcl` sẽ ghi đè template (Packer post-processor handle delete/recreate). Khi update Sysmon config / ART version / Caldera, re-build template tương ứng rồi `terraform apply -replace=...` để tạo lại VM với template mới.

## Khi nào re-build

- Sysmon config thay đổi (vd. update sysmon-modular)
- Wazuh major version mới
- Atomic Red Team có technique mới quan trọng
- Windows eval ISO hết hạn 90 ngày (rearm hoặc download eval mới)
- Quarterly maintenance (security patches)

## Troubleshooting

### `packer init` fail tải plugin

Plugin xenserver host trên GitHub. Nếu corp firewall block: download manual từ <https://github.com/ddelnano/packer-plugin-xenserver/releases> → đặt trong `~/.config/packer/plugins/github.com/ddelnano/xenserver/`.

### Ubuntu autoinstall stuck "Waiting for cloud-init"

Packer HTTP server bind sai interface khi multiple NIC. Force IP qua `-var http_bind_address=<ip>` hoặc env `PACKER_HTTP_ADDR`.

### Windows boot fail "An operating system wasn't found"

`autounattend.xml` partition layout không match disk. Verify `DiskID 0` đúng và disk size >= 40 GB.

### Kali installer dừng chờ confirm

Preseed `partman/confirm_nooverwrite` chưa đủ — thêm `partman-md/confirm_nooverwrite boolean true` nếu disk có RAID metadata cũ.

### Sysmon install fail (network)

Script `02-install-sysmon.ps1` tải binary từ Microsoft + config từ GitHub. Lab build network phải có Internet. Nếu air-gapped, thay bằng path local.

### Atomic Red Team install timeout

PSGallery query chậm. Tăng `winrm_timeout` lên `3h` cho `windows-10.pkr.hcl`.
