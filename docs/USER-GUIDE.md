# SOCBench — User Guide

> Sổ tay tra cứu khi lab đã `vagrant up` xong: URL các dashboard, credentials mặc định, cách SSH/RDP vào từng VM, và cheatsheet các thao tác hằng ngày.
>
> Cài đặt lần đầu: xem [INSTALL.md](INSTALL.md). Khi gặp lỗi: xem [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

---

## 1. Quick reference

### 1.1. Bốn VM của lab

| VM | IP nội bộ | Vai trò | OS | RAM | vCPU |
|---|---|---|---|---|---|
| `wazuh-aio` | `192.168.56.10` | Wazuh Manager + Indexer + Dashboard | Ubuntu 22.04 | 8 GB | 4 |
| `win-ep-01` | `192.168.56.20` | Windows endpoint (Sysmon + ART + Wazuh agent) | Windows 10 | 4 GB | 2 |
| `lin-ep-01` | `192.168.56.21` | Linux endpoint (auditd + Wazuh agent) | Ubuntu 22.04 | 2 GB | 2 |
| `kali-attacker` | `192.168.56.30` | Caldera C2 + Ansible control node | Kali Rolling | 4 GB | 2 |

> Subnet `192.168.56.0/24` là host-only network. Host vẫn truy cập được trực tiếp các IP này. Nếu host không reach được, xem [TROUBLESHOOTING.md §1](TROUBLESHOOTING.md).

### 1.2. Web UI

| Service | URL trực tiếp (qua host-only) | URL qua port-forward (localhost) | Credentials |
|---|---|---|---|
| **Wazuh Dashboard** | <https://192.168.56.10> | <https://localhost:8443> | `admin` / *(xem §2.1)* |
| **Caldera UI** | <http://192.168.56.30:8888> | <http://localhost:8888> | `red` / `admin` |

> Wazuh Dashboard dùng TLS self-signed → trình duyệt sẽ cảnh báo "Your connection is not private". Click **Advanced → Proceed to 192.168.56.10 (unsafe)**. Đây là lab, không phải production.

### 1.3. SSH / WinRM / RDP

| VM | Phương thức | Lệnh nhanh | Credentials |
|---|---|---|---|
| `wazuh-aio` | SSH | `vagrant ssh wazuh-aio` | `vagrant` / `vagrant` |
| `win-ep-01` | WinRM (Ansible) | — *(không SSH; xem §3.3)* | `vagrant` / `vagrant` |
| `win-ep-01` | RDP | `mstsc /v:192.168.56.20` *(cần enable trước, §3.4)* | `vagrant` / `vagrant` |
| `lin-ep-01` | SSH | `vagrant ssh lin-ep-01` | `vagrant` / `vagrant` |
| `kali-attacker` | SSH | `vagrant ssh kali-attacker` | `vagrant` / `vagrant` |

---

## 2. Web UI — chi tiết

### 2.1. Wazuh Dashboard (https://192.168.56.10)

**Lấy mật khẩu admin** (sinh ngẫu nhiên trong lúc Ansible cài Wazuh):

```bash
vagrant ssh wazuh-aio
sudo cat /root/wazuh-credentials.txt
```

Output có dạng:

```
# Admin user for the web user interface
  username: admin
  password: <random-password>

# Users for the API
  username: wazuh-wui
  password: <random>
...
```

Login với `admin` + password lấy ở trên. Sau khi vào:

| Module | Đường dẫn UI | Dùng để |
|---|---|---|
| **Agents** | sidebar → *Agents* | Verify 2 endpoint đã enroll, status `Active` |
| **Security events** | *Threat Hunting → Security events* | Xem alerts realtime trong session |
| **MITRE ATT&CK** | *Threat Hunting → MITRE ATT&CK* | Map alerts theo technique |
| **Discover** | *Explore → Discover* | Query raw events bằng KQL |

> Khi chạy `make session`, alerts tương ứng với từng inject sẽ hiện ở *Security events*. Điều chỉnh time range về **Last 1 hour** nếu thấy trống.

### 2.2. Caldera UI (http://192.168.56.30:8888)

Caldera chạy ở `--insecure` mode (default ADMIN API key) — chỉ phù hợp lab, **không bao giờ expose ra mạng thật**.

| Item | Value |
|---|---|
| Default user (red team) | `red` / `admin` |
| Default user (blue team) | `blue` / `admin` |
| API key (default) | `ADMIN123` — verify: `grep "api_key" /opt/caldera/conf/default.yml` trên Kali |
| Service control | `sudo systemctl {status,restart} caldera` |
| Service log | `sudo journalctl -u caldera -f` |

**Lấy API key thủ công:**

```bash
vagrant ssh kali-attacker
grep "api_key" /opt/caldera/conf/default.yml
```

> Tóm tắt nhanh; thao tác đầy đủ (deploy Sandcat agent, tạo adversary, chạy operation, đọc operation report, map Caldera event sang Wazuh alert, troubleshoot) — xem [CALDERA-GUIDE.md](CALDERA-GUIDE.md).

---

## 3. SSH / WinRM / RDP — chi tiết

### 3.1. SSH qua `vagrant ssh` (cách dễ nhất)

```bash
vagrant ssh wazuh-aio       # → Ubuntu shell, user vagrant, sudo NOPASSWD
vagrant ssh lin-ep-01
vagrant ssh kali-attacker   # → Kali shell, /vagrant đã mount
exit                        # thoát về host
```

`vagrant ssh` tự nhặt IP, port, private key — không cần nhớ gì.

### 3.2. SSH trực tiếp (không qua Vagrant)

Khi muốn dùng VS Code Remote-SSH, SCP file, hoặc tool khác:

```bash
# Đường dẫn private key tự sinh:
#   .vagrant/machines/<vm>/<provider>/private_key
# (provider = "vmware_desktop" hoặc "virtualbox")

ssh -i .vagrant/machines/wazuh-aio/vmware_desktop/private_key \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    vagrant@192.168.56.10
```

VS Code Remote-SSH config (`~/.ssh/config` ở host):

```
Host socbench-wazuh
  HostName 192.168.56.10
  User vagrant
  IdentityFile C:/projects/SOCBench/.vagrant/machines/wazuh-aio/vmware_desktop/private_key
  StrictHostKeyChecking no
  UserKnownHostsFile NUL
```

> Trên Linux/macOS dùng `/dev/null` thay cho `NUL`.

### 3.3. WinRM vào `win-ep-01`

`win-ep-01` không có SSH — communicator là **WinRM** trên port 5985 (HTTP, basic auth — chỉ chấp nhận được vì là lab).

Từ host:

```powershell
# PowerShell
$cred = Get-Credential vagrant   # nhập password "vagrant"
Enter-PSSession -ComputerName 192.168.56.20 -Credential $cred -Authentication Basic
```

Trước khi dùng, host phải trust target (chạy 1 lần, admin shell):

```powershell
Set-Item WSMan:\localhost\Client\TrustedHosts -Value "192.168.56.20" -Force
```

Từ trong Kali (đã có `pywinrm` sau bootstrap):

```bash
ansible win-ep-01 -m win_command -a "whoami"
```

### 3.4. RDP vào `win-ep-01`

Box `gusztavvargadr/windows-10` mặc định **đã enable RDP**, nhưng firewall có thể chặn từ network profile lạ. Cách bật chắc chắn:

```powershell
# PowerShell remoting từ host (dùng setup ở §3.3 trước)
Invoke-Command -ComputerName 192.168.56.20 -Credential $cred -Authentication Basic -ScriptBlock {
  Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
  Enable-NetFirewallRule -DisplayGroup 'Remote Desktop'
}
```

Sau đó RDP từ host:

```powershell
mstsc /v:192.168.56.20
# Username: vagrant
# Password: vagrant
```

> Nếu vẫn fail, mở VMware Workstation → đưa VM `win-ep-01` vào library (xem §4) → console → login GUI và verify Network adapter có IP `192.168.56.20`. Nếu network profile vẫn là *Public*, RDP firewall rule không apply — đổi sang *Private* trong Settings → Network.

### 3.5. GUI console (qua VMware Workstation)

Trong `Vagrantfile`, mỗi VM được set `v.gui = false` → boot headless. Vẫn có thể mở console qua VMware Workstation UI:

1. **VMware Workstation** → File → **Scan for Virtual Machines** → trỏ đến `C:\projects\SOCBench\.vagrant\machines\` → Scan.
2. VMs xuất hiện trong Library → double-click để mở console.

> **Đừng** dùng nút Power Off / Reset trong VMware UI khi đang quản lý qua Vagrant — sẽ làm `vagrant status` lệch state. Chỉ dùng UI để **xem màn hình** khi cần debug GUI (login Windows desktop, chạy app GUI trong Kali, v.v.).

> Nếu muốn hẳn GUI khi `vagrant up`, sửa `v.gui = false` thành `v.gui = true` trong `Vagrantfile` (mỗi VM một block) rồi `vagrant reload <vm>`.

---

## 4. Cheatsheet thao tác hằng ngày

### 4.1. Vagrant lifecycle

```bash
# Trạng thái
vagrant status
vagrant global-status              # tất cả Vagrant project trên máy

# Start / stop từng VM
vagrant up <vm>                    # ví dụ: vagrant up kali-attacker
vagrant halt <vm>                  # graceful shutdown
vagrant suspend <vm>               # save state (RAM dump → ổ cứng)
vagrant resume <vm>

# Reboot
vagrant reload <vm>                # = halt + up, không re-provision
vagrant reload <vm> --provision    # = halt + up + chạy lại provision script

# Snapshot
vagrant snapshot list <vm>
vagrant snapshot save <vm> <name>
vagrant snapshot restore <vm> <name>

# Hủy
vagrant destroy <vm>               # xoá VM (giữ box)
vagrant destroy -f                 # xoá tất cả, không hỏi
```

### 4.2. Wazuh thao tác nhanh

> **Chạy ở đâu — đọc trước:**
>
> - Lệnh có `vagrant ssh ...` và `make logs` → **trên host** (Vagrant CLI chỉ có ở host).
> - `make sync-rules` → **trên Kali, từ `/vagrant`** vì nó gọi `ansible-playbook` ([Makefile:96](../Makefile#L96)) — Ansible không chạy native trên Windows.

**Trên host (Windows shell):**

```bash
# List agents
vagrant ssh wazuh-aio -c "sudo /var/ossec/bin/agent_control -l"

# Tail alerts realtime
make logs
# = vagrant ssh wazuh-aio -c "sudo tail -f /var/ossec/logs/alerts/alerts.json"

# Restart manager (sau khi sửa rules thủ công, không qua sync-rules)
vagrant ssh wazuh-aio -c "sudo systemctl restart wazuh-manager"
```

**Trên Kali (sau `vagrant ssh kali-attacker` và `cd /vagrant`):**

```bash
# Push custom rules từ host vào wazuh-aio + restart manager
make sync-rules
```

Custom rules nằm ở [ansible/roles/wazuh-manager/files/local_rules.xml](../ansible/roles/wazuh-manager/files/local_rules.xml) (sửa từ host vì repo mount vào `/vagrant` của Kali) → SSH vào Kali → `cd /vagrant` → `make sync-rules` để push + restart.

### 4.3. Endpoint logs

| Endpoint | Log file chính | Lệnh tail |
|---|---|---|
| `wazuh-aio` (manager) | `/var/ossec/logs/alerts/alerts.json` | `sudo tail -f /var/ossec/logs/alerts/alerts.json` |
| `wazuh-aio` (manager) | `/var/ossec/logs/ossec.log` | `sudo tail -f /var/ossec/logs/ossec.log` |
| `lin-ep-01` (agent) | `/var/ossec/logs/ossec.log` | `sudo tail -f /var/ossec/logs/ossec.log` |
| `lin-ep-01` (auditd) | `/var/log/audit/audit.log` | `sudo tail -f /var/log/audit/audit.log` |
| `win-ep-01` (agent) | `C:\Program Files (x86)\ossec-agent\ossec.log` | `Get-Content -Wait -Tail 50 ...` |
| `win-ep-01` (Sysmon) | Event Viewer → *Microsoft → Windows → Sysmon → Operational* | `Get-WinEvent -LogName "Microsoft-Windows-Sysmon/Operational" -MaxEvents 20` |
| `kali-attacker` (Caldera) | `journalctl -u caldera` | `sudo journalctl -u caldera -f` |

### 4.4. Training session

> **Chạy ở đâu:** `make session` và `make score` phải chạy **trên Kali (`kali-attacker`)**, không phải trên host. Lý do: [scripts/run-session.py](../scripts/run-session.py) cần `pywinrm` + `requests` + `pyyaml` (đã cài sẵn trên Kali qua [bootstrap-kali-control.sh](../bootstrap-kali-control.sh)) và phải reach được cả 4 VM trong subnet `192.168.56.0/24`. Repo của host được Vagrant mount vào `/vagrant` trong Kali nên file output (`ground-truth/`, `reports/`) hiện luôn ở host.
>
> **Quy tắc chung:**
>
> - Lệnh `make session` / `make score` / `ansible-playbook` → **trong Kali, từ `/vagrant`**.
> - Lệnh `vagrant ...` / `make logs` / `make reset` / `make snapshot` → **trên host** (Vagrant CLI không có trong Kali).
>
> **Prerequisite (one-time, sau lần `vagrant up` đầu tiên):** một số atomic test có `elevation_required: true` (vd. T1003.001 LSASS dump). WinRM basic auth cho local admin (vagrant) chỉ trả filtered token mặc định → ART framework gọi `Start-Process -Verb RunAs` trong session non-interactive sẽ fail với "Access is denied". Apply policy `LocalAccountTokenFilterPolicy=1` trước khi chạy session đầu tiên (chạy 1 lần, không lặp lại):
>
> ```bash
> # Trong Kali, từ /vagrant
> ansible-playbook -i ansible/inventory.yml ansible/site.yml --limit win-ep-01 --tags winrm
> ```
>
> Nếu deploy lần đầu bằng `make deploy`, task này đã được apply tự động — bỏ qua.

```bash
# Bước 1 — SSH vào Kali (từ host)
vagrant ssh kali-attacker

# Bước 2 — Trong Kali, vào thư mục repo đã được mount
cd /vagrant

# Bước 3 — Chạy 1 session (60 phút theo session-<ID>.yml)
make session SESSION_ID=001            # session 001 (Foundation)
make session SESSION_ID=002            # session 002 (LOLBin Discrimination)
# Output (ghi vào /vagrant/... → hiện luôn ở host):
#   ground-truth/session-<ID>-truth.json
#   reports/session-<ID>-alerts.json

# Bước 4 — Chấm bài analyst (vẫn trong Kali, /vagrant)
make score SESSION_ID=001 ANSWERS=analyst-answers/trainee-a.csv
# Output: reports/session-001-trainee-a-scorecard.html
```

```bash
# Bước 5 — Reset lab về clean baseline trước session sau (CHẠY TRÊN HOST)
exit                # thoát khỏi Kali về host shell
make reset
```

> **Giữa hai session:** luôn `make reset` để revert VM về clean-baseline. Bỏ qua bước này → artifact của session trước (registry key, scheduled task, file trong `%TEMP%`...) sẽ tồn tại sang session sau và làm sai lệch alerts.

### 4.5. Available training sessions

| Session | Theme | Inject mix | Techniques | Difficulty | Mục đích |
|---|---|---|---|---|---|
| [001](../scripts/injects/session-001.yml) | Foundation | 6 TP + 5 FP + 2 NOISE | T1059.001, T1003.001, T1053.005, T1547.001, T1071.001 | easy → medium | Tier 1 trainee — PowerShell, scheduled task, registry persistence, basic C2 |
| [002](../scripts/injects/session-002.yml) | LOLBin Discrimination | 5 TP + 4 FP + 2 NOISE | T1047, T1197, T1140, T1218.011, T1003.001 (carry-over) | medium → hard | Tier 1+/Tier 2 — phân biệt admin tooling vs LOLBin abuse cho WMI/BITS/certutil/rundll32 |

> **Lộ trình đề xuất:** chạy 001 trước để analyst làm quen format scorecard → debrief → 002 cho LOLBin (binary trùng 100%, decision tree nằm ở cmdline args + path + signature).

**FP lookalike catalog** ([admin-lookalike.ps1](../ansible/roles/windows-endpoint/files/admin-lookalike.ps1)) — 10 type sẵn dùng để viết session mới:

| Type | Pair với TP | Pattern phân biệt |
|---|---|---|
| `encoded-ps` | T1059.001 | decode base64 → benign cmdlet (Get-Service) vs `IEX`/`FromBase64String` |
| `sched-task` | T1053.005 | target binary MS-signed (robocopy) vs binary trong temp/atomic |
| `run-key` | T1547.001 | path = Program Files (signed) vs `%TEMP%`/`%APPDATA%` |
| `defender-scan` | (NOISE) | MsMpEng.exe enumeration — không pair, dùng làm noise |
| `reg-modify` | T1112 | registry policy hợp lệ vs malicious key |
| `user-create` | T1136.001 | account có description quy trình IT vs tạo lén |
| `wmi-query` | T1047 | `wmic ... get` (read-only) vs `process call create` |
| `bitsadmin-download` | T1197 | URL = aka.ms / *.microsoft.com vs external host |
| `certutil-decode` | T1140 | output `.cer` (cert) vs output `.exe`/`.dll` có execute follow-up |
| `rundll32-control-panel` | T1218.011 | DLL ở System32, MS signed vs DLL ở user-writable path, unsigned |

**Viết session mới — 2 cách:**

- **Cách A (manual, full control):** copy [scripts/injects/session-002.yml](../scripts/injects/session-002.yml) làm template, đổi `lookalike_type` theo bảng catalog ở trên, viết `rationale` cho từng inject. Dùng khi cần kiểm soát thứ tự inject + viết debrief notes chi tiết.
- **Cách B (auto-generate):** dùng [scripts/generate-schedule.py](../scripts/generate-schedule.py) sinh schedule với ratio TP:FP tùy chỉnh. Nhanh nhưng thiếu `rationale` field — phải tự thêm sau nếu muốn scorecard có giải thích.

> **Chạy ở đâu:** giống `make session` — **trên Kali, từ `/vagrant`**. Lý do:
>
> - `pyyaml` đã cài sẵn trên Kali ([bootstrap-kali-control.sh](../bootstrap-kali-control.sh)), không cần setup Python trên host.
> - Output rớt vào `/vagrant/scripts/injects/` → hiện ngay ở host (Vagrant mount), commit Git từ host.
> - Cùng shell session với `make session` → generate xong chạy luôn được, không phải đổi terminal.

```bash
# Bước 1 — SSH vào Kali (từ host)
vagrant ssh kali-attacker

# Bước 2 — Vào thư mục repo đã mount
cd /vagrant

# Bước 3 — Generate schedule mới
python3 scripts/generate-schedule.py \
    --duration 90 \
    --ratio 30:70 \
    --techniques T1047,T1197,T1140,T1218.011 \
    --output scripts/injects/session-003.yml

# Bước 4 — (Tùy chọn) review file vừa sinh, thêm rationale cho từng inject
nano scripts/injects/session-003.yml

# Bước 5 — Chạy session vừa generate
make session SESSION_ID=003
```

**Tham số `generate-schedule.py`:**

| Flag | Mặc định | Ý nghĩa |
|---|---|---|
| `--duration` | 60 | Tổng thời gian session tính bằng phút. Generator chia ~5 phút/inject → `n_inject = duration // 5`. |
| `--ratio` | `30:70` | Tỷ lệ TP:FP. `20:80` = nhiều FP để luyện triage; `50:50` = balanced; `70:30` = thiên về detection. |
| `--techniques` | toàn bộ catalog | Danh sách MITRE ID phân tách bởi dấu phẩy. Chỉ technique có trong `TECHNIQUE_CATALOG` mới được dùng. |
| `--output` | bắt buộc | Đường dẫn YAML output. Convention: `scripts/injects/session-XXX.yml`. |

**Catalog technique hiện có** ([generate-schedule.py:18](../scripts/generate-schedule.py#L18)):

`T1059.001`, `T1003.001`, `T1053.005`, `T1547.001`, `T1071.001`, `T1218.011`, `T1136.001`, `T1112`, `T1082`, `T1105`, `T1047`, `T1197`, `T1140` (13 technique, 10 trong số đó có FP lookalike pair).

### 4.6. Reset & re-deploy

```bash
# Nhẹ: revert snapshot (nhanh, ~30s)
make reset

# Vừa: tạo lại snapshot mới (sau khi update config)
vagrant snapshot delete <vm> clean-baseline
make snapshot

# Nặng: destroy + provision lại từ đầu (~30 phút)
vagrant destroy -f
vagrant up
# rồi chạy lại Ansible từ Kali (xem INSTALL.md §2 bước 2-4)
```

---

## 5. File / thư mục quan trọng trên host

| Path | Nội dung |
|---|---|
| `Vagrantfile` | Định nghĩa 4 VM (đang ở mode VMware) |
| `Vagrantfile.VirtualBox` | Backup bản VirtualBox |
| `ansible/inventory.yml` | Hostname + IP + credentials cho Ansible |
| `ansible/site.yml` | Master playbook |
| `scripts/run-session.py` | Inject orchestrator (chạy session) |
| `scripts/score-session.py` | Tính confusion matrix + sinh HTML scorecard |
| `scripts/injects/session-*.yml` | Inject schedules (TP/FP/NOISE timeline) |
| `wazuh-config/` | Custom Wazuh rules trước khi push |
| `ground-truth/session-*.json` | Auto-generated, gitignored |
| `reports/session-*.html` | Scorecards, gitignored |
| `.vagrant/machines/<vm>/<provider>/private_key` | SSH key vào VM (mode 0600) |

---

## 6. Network map

```
HOST (Windows)
  ├─ host-only adapter @ 192.168.56.1
  │     │
  │     ├──→ 192.168.56.10  wazuh-aio       :443 (Dashboard) :1514 :1515 :55000 (API)
  │     ├──→ 192.168.56.20  win-ep-01       :3389 (RDP) :5985 (WinRM)
  │     ├──→ 192.168.56.21  lin-ep-01       :22 (SSH)
  │     └──→ 192.168.56.30  kali-attacker   :22 (SSH) :8888 (Caldera)
  │
  └─ Port forwards (NAT, qua localhost):
        localhost:8443  →  wazuh-aio:443
        localhost:8888  →  kali-attacker:8888
```

> Khi VPN bật, host-only IP `192.168.56.x` có thể không reach được; lúc đó dùng `localhost:8443` và `localhost:8888` qua port-forward thay vì IP trực tiếp.

---

## 7. Credentials — tổng hợp

| Hệ thống | User | Password / Key | Lấy ở đâu |
|---|---|---|---|
| Vagrant SSH (Linux/Kali) | `vagrant` | `vagrant` *(hoặc public key)* | Built-in Vagrant convention |
| Vagrant SSH private key | — | `.vagrant/machines/<vm>/<provider>/private_key` | Auto-generated khi `vagrant up` |
| WinRM `win-ep-01` | `vagrant` | `vagrant` | [Vagrantfile:43-44](../Vagrantfile#L43-L44) |
| RDP `win-ep-01` | `vagrant` | `vagrant` | Same as WinRM |
| Wazuh Dashboard | `admin` | random | `wazuh-aio:/root/wazuh-credentials.txt` |
| Wazuh API | `wazuh-wui` | random | Same file |
| Caldera red team | `red` | `admin` | [ansible/roles/kali-attacker/tasks/main.yml:73](../ansible/roles/kali-attacker/tasks/main.yml#L73) |
| Caldera blue team | `blue` | `admin` | Caldera default |
| Caldera API key (red) | — | random | `kali-attacker:/opt/caldera/conf/default.yml` (key `api_key_red`) |

> Tất cả là credentials lab. **Không** tái sử dụng cho môi trường thật. Nếu lab bị expose ra internet (qua public IP, port-forward router, ngrok…), coi như compromise toàn bộ và destroy + re-deploy.

---

## 8. Khi nào xem doc nào

| Tình huống | Doc |
|---|---|
| Cài lần đầu | [INSTALL.md](INSTALL.md) |
| Lab đã chạy, cần URL / cred / lệnh | **USER-GUIDE.md** *(file này)* |
| `vagrant up` lỗi, agent không enroll, Caldera 8888 không lên | [TROUBLESHOOTING.md](TROUBLESHOOTING.md) |
| Muốn hiểu inject schedule + scoring | [README.md](../README.md) §"How injects work", §"Scoring metrics" |
| Deploy cho cohort (multi-analyst) | [INSTALL-XCPNG.md](INSTALL-XCPNG.md) |
