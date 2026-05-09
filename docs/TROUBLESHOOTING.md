# SOCBench — Troubleshooting

> Tài liệu này tách ra từ [INSTALL.md](INSTALL.md). Dùng kèm trong và sau khi cài đặt; mỗi mục bám vào một triệu chứng cụ thể, có root-cause và fix dứt điểm. Tránh patch tạm.

**Index nhanh:**

- [1. Vagrant up / provision lỗi](#1-vagrant-up--provision-lỗi)
  - [1.1. WinRM `Set-WSManQuickConfig` fail — `Code=2150859113` (Public network profile)](#11-winrm-set-wsmanquickconfig-fail--code2150859113-public-network-profile)
  - [1.2. WinRM timeout — `win-ep-01` không respond](#12-winrm-timeout--win-ep-01-không-respond)
- [2. Wazuh agent không enroll](#2-wazuh-agent-không-enroll)
- [3. Caldera UI không vào được port 8888](#3-caldera-ui-không-vào-được-port-8888)
- [4. Logs ở đâu](#4-logs-ở-đâu)
- [5. Khi nào cần chạy lại từ đầu](#5-khi-nào-cần-chạy-lại-từ-đầu)

---

## 1. Vagrant up / provision lỗi

### 1.1. WinRM `Set-WSManQuickConfig` fail — `Code=2150859113` (Public network profile)

**Triệu chứng:**

```
win-ep-01: WinRM is already set up to receive requests on this computer.
win-ep-01: Set-WSManQuickConfig : <f:WSManFault ... Code="2150859113"
win-ep-01: WinRM firewall exception will not work since one of the network
win-ep-01: connection types on this machine is set to Public. Change the network
win-ep-01: connection type to either Domain or Private and try again.
```

`vagrant up win-ep-01` (hoặc `vagrant provision win-ep-01`) chạy provision script `Enable-PSRemoting -Force` rồi crash.

**Nguyên nhân gốc:**

- Adapter `private_network` của Vagrant (IP `192.168.56.20`) không có default gateway → Windows phân loại nó là **Public**.
- `Set-WSManQuickConfig` (gọi ngầm bởi `Enable-PSRemoting -Force`) **từ chối** tạo firewall exception trên Public profile vì lý do bảo mật.
- WinRM listener cơ bản đã bật sẵn từ box `gusztavvargadr/windows-10` (đó là lý do dòng đầu nói *"WinRM is already set up"*); chỉ bước cấu hình lại là chết.

**Fix dứt điểm — đã apply trong [Vagrantfile](../Vagrantfile):**

Provision block của `win-ep-01` (~dòng 53–67) phải có 2 thứ:

1. **Đổi mọi network profile đang là Public sang Private** trước khi gọi WinRM.
2. **Thêm flag `-SkipNetworkProfileCheck`** cho `Enable-PSRemoting` để chống regression.

```ruby
w.vm.provision "shell", inline: <<-PS, privileged: true
  try {
    Get-NetConnectionProfile -ErrorAction SilentlyContinue | ForEach-Object {
      if ($_.NetworkCategory -eq 'Public') {
        Set-NetConnectionProfile -InterfaceIndex $_.InterfaceIndex -NetworkCategory Private -ErrorAction SilentlyContinue
      }
    }
  } catch {
    Write-Host "Warning: could not change network profile, continuing..."
  }

  Set-Item WSMan:\\localhost\\Client\\TrustedHosts -Value "*" -Force
  Enable-PSRemoting -Force -SkipNetworkProfileCheck
  Set-Item WSMan:\\localhost\\Service\\Auth\\Basic -Value $true
PS
```

**Re-run sau khi đã sửa Vagrantfile:**

```powershell
# Cách 1 — chỉ chạy lại provisioner (nhanh, không reboot VM)
vagrant provision win-ep-01

# Cách 2 — nếu Cách 1 vẫn fail (WinRM service bị partial-config từ lần fail trước)
vagrant destroy win-ep-01 -f
vagrant up win-ep-01
```

**Verify:**

```powershell
vagrant winrm win-ep-01 -c "Get-NetConnectionProfile | Select InterfaceAlias, NetworkCategory"
# Không adapter nào còn Public.

vagrant winrm win-ep-01 -c "Get-Service WinRM"
# Status = Running.
```

> **Note cho Packer image (nếu dùng):** Khi build Windows image bằng [packer/windows-10.pkr.hcl](../packer/windows-10.pkr.hcl), bake sẵn cả 2 thứ vào image (set network profile Private + `Enable-PSRemoting -SkipNetworkProfileCheck`) để VM xuống host nào cũng không lặp lại lỗi này.

---

### 1.2. WinRM timeout — `win-ep-01` không respond

**Triệu chứng:**

- `vagrant up` báo `Timed out while waiting for the machine to boot`.
- Bootstrap script báo `WinRM ping fail`.
- Ansible task trên `windows_endpoints` treo ở `Gathering Facts`.

**Phân biệt với [§1.1](#11-winrm-set-wsmanquickconfig-fail--code2150859113-public-network-profile):** §1.1 là WinRM **bị reject config**; §1.2 là WinRM **không response gì**.

**Nguyên nhân hay gặp:**

- Box `gusztavvargadr/windows-10` boot rất chậm lần đầu (Sysprep + auto-login mất 5–10 phút). Vagrant default `boot_timeout = 300s` có thể chưa đủ.
- WinRM service chưa kịp khởi động khi Vagrant probe.
- Host firewall block port 5985 trên adapter VirtualBox/VMware.

**Cách xử lý:**

```powershell
# 1. Đợi thêm rồi thử reload
vagrant reload win-ep-01

# 2. Vào VM kiểm tra WinRM
vagrant ssh win-ep-01    # nếu được
# Hoặc qua console GUI nếu vagrant ssh fail:
#   Test-WSMan
#   Get-Service WinRM
#   winrm quickconfig

# 3. Tăng timeout boot trong Vagrantfile
#    config.vm.boot_timeout = 600   (default 300)
```

Nếu vẫn fail, mở GUI VM (`v.gui = true` trong Vagrantfile rồi `vagrant reload`) xem Windows có stuck ở screen nào (OOBE, license, update) không.

---

## 2. Wazuh agent không enroll

**Triệu chứng:**

- `agent_control -l` chỉ hiện manager, không có agent.
- Wazuh Dashboard tab `Agents` trống.

**Nguyên nhân hay gặp:**

- Agent service chưa start sau khi cài.
- Sai `WAZUH_MANAGER` IP trong agent config.
- Manager port 1514/UDP, 1515/TCP bị firewall.

**Cách check:**

**Trên manager (`vagrant ssh wazuh-aio`):**

```bash
sudo /var/ossec/bin/agent_control -l           # list agents
sudo tail -50 /var/ossec/logs/ossec.log        # log manager
sudo ss -tulnp | grep -E '1514|1515'           # port listening?
```

**Trên Linux endpoint (`vagrant ssh lin-ep-01`):**

```bash
sudo systemctl status wazuh-agent
sudo tail -50 /var/ossec/logs/ossec.log
sudo grep -E 'address|MANAGER' /var/ossec/etc/ossec.conf
```

**Trên Windows endpoint** (PowerShell trong VM):

```powershell
Get-Service WazuhSvc
Get-Content "C:\Program Files (x86)\ossec-agent\ossec.log" -Tail 50
Get-Content "C:\Program Files (x86)\ossec-agent\ossec.conf" | Select-String "address"
```

**Fix nhanh:** chạy lại playbook chỉ cho agent role:

```bash
# Trong Kali:
cd /vagrant/ansible
ansible-playbook -i inventory.yml site.yml --limit linux_endpoints
ansible-playbook -i inventory.yml site.yml --limit windows_endpoints
```

---

## 3. Caldera UI không vào được port 8888

**Triệu chứng:**

- `curl http://192.168.56.30:8888` timeout hoặc connection refused.
- Browser host không mở được `http://localhost:8888` (forwarded port).

**Nguyên nhân hay gặp:**

- Caldera service chưa start (cài lâu, fail dependency).
- Port 8888 trên host đã có process khác chiếm (Jupyter, các tool dev khác).
- Firewall của Kali block.

**Cách check:**

**Trên host (port forward conflict):**

```bash
# Windows
netstat -ano | findstr :8888

# macOS / Linux
lsof -i :8888
```

Nếu có process chiếm 8888, đổi `forwarded_port` trong [Vagrantfile](../Vagrantfile) (ví dụ host 8889) rồi `vagrant reload kali-attacker`.

**Trong Kali:**

```bash
vagrant ssh kali-attacker
sudo systemctl status caldera     # nếu chạy như service
ps aux | grep caldera
sudo ss -tulnp | grep 8888
cd ~/caldera && tail -50 server.log   # đường dẫn tuỳ Ansible role
```

**Fix:** restart Caldera process. Default credentials `red/admin` (hoặc API key `ADMIN123` trong [run-session.py:48](../scripts/run-session.py#L48)).

---

## 4. Logs ở đâu

| Thành phần | Log location | Ghi chú |
|---|---|---|
| Vagrant | stdout `vagrant up` | Set `VAGRANT_LOG=info` để verbose |
| Wazuh manager | `/var/ossec/logs/ossec.log` | trên `wazuh-aio` |
| Wazuh alerts | `/var/ossec/logs/alerts/alerts.json` | dùng `make logs` để tail |
| Wazuh agent (Linux) | `/var/ossec/logs/ossec.log` | trên `lin-ep-01` |
| Wazuh agent (Win) | `C:\Program Files (x86)\ossec-agent\ossec.log` | trên `win-ep-01` |
| Sysmon | Event Viewer → `Microsoft-Windows-Sysmon/Operational` | hoặc `wevtutil` |
| auditd | `/var/log/audit/audit.log` | trên `lin-ep-01` |
| Caldera | `~/caldera/server.log` (path theo Ansible role) | trên `kali-attacker` |
| Ansible | stdout `ansible-playbook`; thêm `-vvv` để verbose | |
| Inject orchestrator | stdout `make session` | format `HH:MM:SS [LEVEL]` |

**Lệnh hữu ích:**

```bash
# Tail Wazuh alerts realtime (chạy ở host)
make logs

# Inspect alerts JSON cho 1 inject (sau khi session chạy xong)
jq 'select(.rule.id == "100100")' reports/session-001-alerts.json
```

---

## 5. Khi nào cần chạy lại từ đầu

- **Fix structure / file thiếu:** `bash verify-structure.sh` báo missing → bổ sung file rồi chạy lại Bước 4 trong [INSTALL.md](INSTALL.md#2-procedure-step-by-step-lần-đầu).
- **Đổi Wazuh rule:** `make sync-rules` (chạy ở host nếu có ansible, hoặc tương đương trong Kali).
- **VM hỏng không cứu được:** `make reset` revert về `clean-baseline`. Nếu chưa snapshot → `vagrant destroy <vm>` rồi `vagrant up <vm>` rồi chạy lại playbook với `--limit`.
- **Đổi provider VirtualBox ↔ VMware:** swap Vagrantfile theo hướng dẫn trong [INSTALL.md §1](INSTALL.md#1-cài-hypervisor--vagrant-provider), chạy lại bootstrap (sẽ auto-detect và patch inventory).

---

> Không tìm thấy lỗi của bạn ở đây? Mở issue kèm: (1) lệnh chính xác đã chạy, (2) full output, (3) `vagrant --version`, `vagrant plugin list`, hypervisor + version, (4) host OS.
