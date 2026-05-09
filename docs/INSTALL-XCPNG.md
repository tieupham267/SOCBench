# Hướng dẫn deploy SOCBench trên XCP-ng (team / cohort)

> Path **team deployment** — provision lab trên XCP-ng pool dùng chung, mỗi analyst có thể có lab riêng (per-analyst) hoặc share 1 lab (shared). Khác với [INSTALL.md](INSTALL.md) là path **local single-user** với Vagrant.

---

## Tổng quan kiến trúc

```
┌───────────────────────────────────────────────────────────────────┐
│  XCP-ng pool (1 hoặc nhiều host)                                  │
│                                                                   │
│  ┌─ Lab "alice" ────────┐   ┌─ Lab "bob" ────────┐                │
│  │ wazuh-aio-alice      │   │ wazuh-aio-bob      │   per-analyst  │
│  │ win-ep-01-alice      │   │ win-ep-01-bob      │   instances    │
│  │ lin-ep-01-alice      │   │ lin-ep-01-bob      │                │
│  │ kali-attacker-alice  │   │ kali-attacker-bob  │                │
│  │ network: 10.50.10.0/24│  │ network: 10.50.20.0/24│             │
│  └──────────────────────┘   └────────────────────┘                │
│                                                                   │
│  Hoặc:                                                            │
│                                                                   │
│  ┌─ Lab "shared" ───────────────────────────┐                     │
│  │ wazuh-aio + 3 endpoints                  │   shared mode       │
│  │ network: 192.168.56.0/24 (như local)     │                     │
│  └──────────────────────────────────────────┘                     │
└───────────────────────────────────────────────────────────────────┘
        ▲                                ▲
        │ Terraform apply                │ ansible-playbook (qua Kali)
        │ Packer build (one-time)        │
        │                                │
   ┌────┴───────┐                  ┌─────┴───────┐
   │ Ops engineer│                  │ SOC analysts│
   │ (build + tf)│                  │ (mỗi người 1│
   │             │                  │  workspace) │
   └─────────────┘                  └─────────────┘
```

3 stage độc lập:

1. **Packer** (one-time setup): build VM templates → import vào XCP-ng pool
2. **Terraform** (mỗi lab): clone từ template, tạo network, gán IP
3. **Ansible + Python orchestrator** (mỗi session): cài Wazuh/Sysmon/ART/Caldera, chạy injects, score — **giống path local**, không đụng

---

## Prerequisites

| Thành phần | Version | Ghi chú |
|---|---|---|
| XCP-ng | 8.2+ | <https://xcp-ng.org/> |
| Xen Orchestra | Community Edition (free) | Cài qua [XOA](https://xen-orchestra.com/) hoặc tự build từ source |
| Packer | 1.10+ | <https://developer.hashicorp.com/packer/install> |
| Terraform | 1.6+ | <https://developer.hashicorp.com/terraform/install> |
| `xenorchestra` Terraform provider | latest | Auto-install bởi `terraform init` |
| `xenserver-iso` Packer plugin | latest | Auto-install bởi `packer init` |
| ISO files | Ubuntu 22.04 server, Win10 Eval, Kali rolling | Up-load vào XCP-ng ISO SR trước |
| XO API token | — | Tạo trong XO UI → Settings → User → Tokens |

---

## Stage 1 — Build templates với Packer (one-time)

Phase này chỉ chạy **một lần** (hoặc khi Wazuh/ART/Caldera có major version mới). Output là 3 template trong XCP-ng pool, dùng lại cho mọi lab sau.

### 1.1. Chuẩn bị

```bash
cd packer
cp variables.pkr.hcl.example terraform.tfvars  # Hoặc set env vars
```

Edit `variables.pkr.hcl` (hoặc set `PKR_VAR_*` env) với:

- `xo_url`: vd `wss://xo.example.com/api/`
- `xo_username` / `xo_password` (hoặc `xo_token`)
- `xcpng_pool`: tên pool đích
- `iso_sr`: storage repository chứa ISO
- `network_id`: network UUID cho Packer build (cần Internet để apt/choco install)

### 1.2. Build từng template

```bash
packer init .
packer build ubuntu-2204.pkr.hcl    # ~15 phút
packer build kali-rolling.pkr.hcl   # ~20 phút
packer build windows-10.pkr.hcl     # ~40 phút (Windows lâu)
```

Hoặc build song song (cẩn thận RAM trên build host):

```bash
packer build .
```

### 1.3. Verify trong XO UI

Vào XO → **Templates** → phải thấy 3 template mới:

- `socbench-ubuntu-2204` — base cho Wazuh manager + Linux endpoint
- `socbench-windows-10` — endpoint với WinRM enabled, Sysmon, ART pre-cài
- `socbench-kali-rolling` — attacker + Caldera + Ansible control sẵn

Xem chi tiết trong [packer/README.md](../packer/README.md) cho cách tune từng template.

> **Lưu ý Windows licensing:** ISO eval Win10 tồn tại 90 ngày. Sau đó hết hạn, build lại template hoặc rearm.

---

## Stage 2 — Provision lab với Terraform

### 2.1. Khởi tạo

```bash
cd terraform
terraform init
```

### 2.2. Cấu hình XO connection (one-time per ops engineer)

Tạo `terraform.tfvars` (gitignored) hoặc dùng env vars:

```hcl
# terraform.tfvars
xoa_url      = "wss://xo.example.com/api/"
xoa_username = "ops@example.com"
xoa_password = "REDACTED"        # Hoặc XOA_TOKEN env var
xcpng_pool   = "lab-pool-01"
iso_sr_id    = "..."
```

Hoặc:

```bash
export XOA_URL="wss://xo.example.com/api/"
export XOA_TOKEN="..."
```

### 2.3. Per-analyst mode (khuyến nghị cho assessment)

Mỗi analyst có **workspace Terraform riêng** + **VLAN riêng** + **prefix tên VM riêng**. Xem mẫu [terraform/examples/per-analyst.tfvars.example](../terraform/examples/per-analyst.tfvars.example).

```bash
# Tạo workspace cho analyst Alice
terraform workspace new lab-alice
terraform apply -var-file=examples/per-analyst.tfvars -var lab_id=alice

# Cho Bob (workspace + tfvars khác)
terraform workspace new lab-bob
terraform apply -var-file=examples/per-analyst.tfvars -var lab_id=bob
```

Output: `terraform/inventory-<lab_id>.yml` — file inventory Ansible đã render sẵn IP/SSH key path cho lab này.

### 2.4. Shared mode (workshop / demo)

Tất cả analyst nhìn cùng 1 lab. Xem [terraform/examples/shared.tfvars.example](../terraform/examples/shared.tfvars.example).

```bash
terraform workspace new lab-shared
terraform apply -var-file=examples/shared.tfvars
```

### 2.5. Verify

```bash
terraform output -json
# Hoặc:
terraform output ssh_kali_command
# Output: ssh kali@10.50.10.30 -i ~/.ssh/socbench_lab-alice
```

---

## Stage 3 — Configure với Ansible (giống local path)

### 3.1. SSH vào Kali của lab đó

```bash
LAB_ID=alice
ssh kali@$(terraform output -raw kali_ip) -i ~/.ssh/socbench_lab-${LAB_ID}
```

### 3.2. Bootstrap Ansible control node

[bootstrap-kali-control.sh](../bootstrap-kali-control.sh) auto-detect mode XCP-ng (qua biến môi trường `SOCBENCH_PROVIDER=xcpng` hoặc check absence of `.vagrant/`):

```bash
# Sync project lên Kali (Terraform cũng có thể làm qua provisioner)
scp -r -i ~/.ssh/socbench_lab-${LAB_ID} ../SOCBench kali@<ip>:/home/kali/socbench

# Hoặc git clone trên Kali
ssh kali@<ip> -i ... "git clone https://github.com/<your-org>/socbench.git"

# Bootstrap
ssh kali@<ip> -i ... "cd socbench && SOCBENCH_PROVIDER=xcpng bash bootstrap-kali-control.sh"
```

### 3.3. Copy inventory render từ Terraform

```bash
scp terraform/inventory-${LAB_ID}.yml kali@<ip>:/home/kali/socbench/ansible/inventory.yml
```

### 3.4. Run playbook

```bash
ssh kali@<ip> "cd socbench/ansible && ansible-playbook -i inventory.yml site.yml"
```

Từ đây mọi thứ giống local path: `make session`, `make score`, v.v.

---

## Snapshot, restore, cleanup

### Snapshot (clean baseline sau khi config xong)

XCP-ng support snapshot native. Dùng `xo-cli` (Node CLI cho XO):

```bash
xo-cli vm.snapshot id=<vm-uuid> name=clean-baseline
```

Hoặc qua Terraform (resource `xenorchestra_vm` có `snapshot` argument), hoặc XO UI.

### Restore về baseline

```bash
xo-cli vm.revert snapshot=<snapshot-uuid>
```

Cohort training điển hình: ops engineer snapshot 1 lần, analyst tự revert giữa các session.

### Tear down lab

```bash
cd terraform
terraform workspace select lab-${LAB_ID}
terraform destroy -var lab_id=${LAB_ID}
terraform workspace delete lab-${LAB_ID}
```

Templates không bị động — chỉ instances bị xoá.

---

## Network design

### Per-analyst mode

Mỗi lab tạo **private VLAN riêng** trong XCP-ng (qua resource `xenorchestra_network`). CIDR auto-assign:

- `lab-alice`: `10.50.10.0/24`
- `lab-bob`: `10.50.20.0/24`
- `lab-charlie`: `10.50.30.0/24`
- ...

Tránh dùng 192.168.56.0/24 (dành cho local Vagrant) để khỏi confusion khi engineer dùng cả 2 path.

### Shared mode

1 VLAN duy nhất, default CIDR 192.168.56.0/24 (giống local) để inject schedules tái sử dụng được nguyên IP hardcoded.

### Internet access

Lab network mặc định **không có Internet**. Cần Internet (vd. apt update từ Linux endpoint) → tạo NAT gateway VM trong network đó hoặc gắn thêm interface dual-homed cho Kali (1 lab interface + 1 management interface).

---

## Troubleshooting team deployment

### Packer build fail: timeout WinRM

Windows 10 sysprep + autologin lâu. Tăng `winrm_timeout` trong `windows-10.pkr.hcl` lên `2h`. Boot lần đầu có thể stuck ở "Just a moment..." trên ISO eval — verify autounattend.xml render đúng product key dùng cho generic eval (`W269N-WFGWX-YVC9B-4J6C9-T83GX` cho Pro).

### Terraform apply fail: `network_id not found`

XO API trả VLAN list theo pool. Verify:

```bash
xo-cli list-objects type=network | grep <network-name>
```

Copy đúng UUID vào tfvars. Lưu ý `xenorchestra_network` resource sẽ tạo VLAN mới — nếu muốn reuse network có sẵn dùng `data "xenorchestra_network"`.

### Ansible từ Kali không reach được endpoints

- Kiểm tra Kali ở **cùng VLAN** với 3 endpoint khác (Terraform module mặc định attach 4 VM vào cùng `xenorchestra_network`)
- SSH key path trong inventory phải đúng path **bên trong Kali** (không phải path host của ops engineer)
- DHCP vs static IP: per-analyst mode dùng static IP qua cloud-init, shared mode có thể dùng DHCP — phải đồng bộ inventory

### XO API rate limit

XO Community có rate limit nhẹ. Khi 10+ analyst đồng thời `terraform apply`, có thể HTTP 429. Throttle bằng `parallelism = 2` trong terraform CLI hoặc deploy theo batch.

### Cost của idle labs

VM tắt vẫn chiếm storage. Sau cohort kết thúc: `terraform destroy` toàn bộ workspaces. Tự động hoá: cron job xoá workspace > 14 ngày tuổi.

---

## So sánh nhanh với local path

| Aspect | Local (Vagrant) | Team (XCP-ng) |
|---|---|---|
| Setup ban đầu | 30 phút | 2-3 giờ (Packer one-time) |
| Cost | 0 | Hardware XCP-ng host |
| Multi-user | Không | Có, qua workspace |
| Persistent | Tắt máy là tắt | 24/7 |
| Network | Host-only 192.168.56.0/24 | Private VLAN per lab |
| Snapshot | `vagrant snapshot` | `xo-cli vm.snapshot` |
| Use case | Cá nhân học, demo PoC | Cohort training, assessment |

Cả 2 path **share** Ansible roles, Python orchestrator, scoring scripts → maintain 1 lần, dùng 2 nơi.
