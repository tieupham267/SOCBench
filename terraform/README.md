# Terraform module — SOCBench XCP-ng

Provision 1 SOCBench lab (4 VM: Wazuh, Win endpoint, Lin endpoint, Kali) trên XCP-ng pool qua Xen Orchestra API.

> Đây là **path team deployment**. Cho local single-user xem [Vagrantfile](../Vagrantfile) + [docs/INSTALL.md](../docs/INSTALL.md). Doc đầy đủ team flow: [docs/INSTALL-XCPNG.md](../docs/INSTALL-XCPNG.md).

## Prerequisites

- Templates đã build bằng [`../packer/`](../packer/) (one-time)
- Xen Orchestra reachable + API token
- Terraform 1.6+ + provider `vatesfr/xenorchestra` (auto-install qua `terraform init`)

## Quick start

```bash
# 1. Khởi tạo
terraform init

# 2. Cấu hình XO connection (chọn 1 cách)
export TF_VAR_xoa_url="wss://xo.example.com/api/"
export TF_VAR_xoa_token="..."
# hoặc tạo terraform.tfvars (gitignored) với xoa_url, xoa_username, xoa_password

# 3. Per-analyst
terraform workspace new lab-alice
terraform apply -var-file=examples/per-analyst.tfvars \
                -var lab_id=alice \
                -var lab_subnet_octet=10

# 4. Shared
terraform workspace new lab-shared
terraform apply -var-file=examples/shared.tfvars
```

## Output

Sau apply, Terraform render `inventory-<lab_id>.yml` cho Ansible. Copy lên Kali rồi chạy `ansible-playbook`:

```bash
KALI_IP=$(terraform output -raw kali_ip)
SSH_KEY=$(terraform output -raw ssh_kali_command | awk '{print $NF}')

scp -i $SSH_KEY inventory-alice.yml kali@$KALI_IP:/home/kali/socbench/ansible/inventory.yml
ssh -i $SSH_KEY kali@$KALI_IP "cd socbench/ansible && ansible-playbook -i inventory.yml site.yml"
```

## Tenancy modes

| Mode | Network | VM names | Use case |
|---|---|---|---|
| `per-analyst` | VLAN riêng `10.<octet>.0.0/24` | `wazuh-aio-<lab_id>` | Cohort training, assessment |
| `shared` | `192.168.56.0/24` (như local) | `wazuh-aio` | Workshop, demo |

## Cleanup

```bash
terraform workspace select lab-alice
terraform destroy -var-file=examples/per-analyst.tfvars -var lab_id=alice
terraform workspace delete lab-alice
```

## Variables tham khảo

Xem [variables.tf](variables.tf) cho danh sách đầy đủ. Bắt buộc: `xoa_url`, `xcpng_pool`, `lab_id`, `ssh_public_key`, `ssh_private_key_path`.
