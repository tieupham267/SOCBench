# Hướng dẫn cài đặt SOCBench

> Doc này giả định bạn đã có **Vagrant 2.4+** và **Python 3.10+** trên host. Hypervisor (VMware Workstation Pro 17.6.2+ hoặc VirtualBox 7.x) cài theo Section 1 bên dưới.

---

## 1. Cài hypervisor + Vagrant provider

Chọn **một** trong hai path. Project đã chuẩn bị sẵn 2 Vagrantfile:

- `Vagrantfile` — đang ở mode **VMware** (header file ghi `VMware Workstation`)
- `Vagrantfile.VirtualBox` — backup bản VirtualBox

> **Check Vagrantfile hiện tại đang ở mode nào:** xem dòng đầu file. Nếu ghi "VirtualBox" → đang VirtualBox; nếu ghi "VMware" → đang VMware.

### 1.A — Path VMware (recommended nếu đã có VMware Workstation)

VMware Workstation Pro free cho personal use từ 11/2024. Cần **3 thành phần**:

#### Step 1: VMware Workstation

Download từ <https://www.vmware.com/products/workstation-pro.html> → cài bình thường.

Verify:

```powershell
Test-Path "C:\Program Files (x86)\VMware\VMware Workstation\vmware.exe"
```

#### Step 2: Vagrant VMware Utility (binary HashiCorp, cần admin)

1. Download MSI từ <https://developer.hashicorp.com/vagrant/install/vmware>
   (file kiểu `vagrant-vmware-utility_*_x86_64.msi`, ~10 MB)
2. Click phải MSI → **Run as administrator** → Next → Install
3. Verify service running:

```powershell
Get-Service "Vagrant VMware Utility"
# Status phải là Running
```

> Nếu Windows SmartScreen chặn: `More info` → `Run anyway`. MSI đã được HashiCorp signed.

#### Step 3: Vagrant plugin

```powershell
vagrant plugin install vagrant-vmware-desktop
```

Verify:

```powershell
vagrant plugin list
# Phải thấy: vagrant-vmware-desktop (3.x.x)
```

#### Step 4: Đảm bảo Vagrantfile đang ở mode VMware

Nếu hiện tại `Vagrantfile` là bản VirtualBox (dòng đầu ghi `VirtualBox`), swap:

```powershell
Move-Item Vagrantfile Vagrantfile.VirtualBox -Force
Move-Item Vagrantfile.vmware Vagrantfile
```

Sau Section 1, ở Section 2 chạy `vagrant up` (hoặc `vagrant up --provider=vmware_desktop` cho explicit lần đầu).

#### Step 5: Cấu hình VMnet host-only cho subnet `192.168.56.0/24`

> **Bắt buộc với VMware.** Plugin `vagrant-vmware-desktop` chỉ set IP bên trong guest (`192.168.56.10/20/21/30`) và gắn VM vào một VMnet có sẵn (thường là VMnet2), nhưng **không tự cấu hình subnet cho VMnet đó trên host**. Hệ quả: host adapter rơi về APIPA `169.254.x.x`, host Windows không có route đến `192.168.56.0/24` → `ping 192.168.56.30` time out, Ansible từ host không reach được VM. (VirtualBox không gặp vấn đề này vì tự tạo `vboxnet0` đúng subnet.)
>
> Triệu chứng nhận biết:
>
> ```powershell
> Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceAlias -like "*VMnet*" }
> # Nếu không có dòng nào IP = 192.168.56.1 → cần làm Step 5
> ```

**Procedure (chỉ làm 1 lần, GUI an toàn nhất):**

1. (Nên) Halt VMs để tránh kết nối bị reset giữa chừng:

   ```powershell
   vagrant halt
   ```

2. Mở **Virtual Network Editor** as Administrator:
   - Start → gõ "Virtual Network Editor" → click phải → **Run as administrator**
   - Hoặc chạy: `C:\Program Files (x86)\VMware\VMware Workstation\vmnetcfg.exe` (run as admin)

3. Click **Change Settings** (UAC prompt) để được edit.

4. Chọn **VMnet2** trong list (nếu chưa có, click **Add Network…** → chọn VMnet2). Set:
   - **Type**: `Host-only`
   - **Subnet IP**: `192.168.56.0`
   - **Subnet mask**: `255.255.255.0`
   - **Use local DHCP service to distribute IP address to VMs**: **BỎ TICK** (Vagrant tự gán static IP trong guest)
   - **Connect a host virtual adapter to this network**: **TICK**

5. **Apply** → **OK**.

6. Verify host adapter đã có IP `192.168.56.1`:

   ```powershell
   Get-NetIPAddress -InterfaceAlias "VMware Network Adapter VMnet2" -AddressFamily IPv4
   # IPAddress phải = 192.168.56.1, PrefixLength = 24
   ```

7. Khởi động lại VMs và test ping từ host:

   ```powershell
   vagrant up
   ping 192.168.56.10   # wazuh-aio
   ping 192.168.56.30   # kali-attacker
   ```

   Cả hai phải reply.

> Nếu sau Step 5 vẫn time out: kiểm tra Windows Defender Firewall trên profile của adapter VMnet2 (đôi khi profile bị set Public, chặn ICMP). Có thể tạm tắt firewall cho profile đó để confirm root cause, rồi mở rule ICMPv4-In cho subnet `192.168.56.0/24`.

### 1.B — Path VirtualBox

#### Step 1: VirtualBox

Download VirtualBox 7.x từ <https://www.virtualbox.org/wiki/Downloads> → cài (cần admin, sẽ install network driver).

Verify:

```powershell
VBoxManage --version
```

> **Conflict Hyper-V:** Trên Windows 10/11, nếu Hyper-V đang bật thì VirtualBox 7 vẫn chạy được (qua WHPX) nhưng performance kém. Tắt Hyper-V cho gọn (chạy trong PowerShell admin):
>
> ```powershell
> bcdedit /set hypervisorlaunchtype off
> # Restart máy
> ```
>
> Bật lại sau: `bcdedit /set hypervisorlaunchtype auto`.

#### Step 2: Đảm bảo Vagrantfile đang ở mode VirtualBox

Nếu hiện tại `Vagrantfile` là bản VMware, swap:

```powershell
Move-Item Vagrantfile Vagrantfile.vmware -Force
Move-Item Vagrantfile.VirtualBox Vagrantfile
```

VirtualBox không cần plugin riêng — provider built-in của Vagrant.

---

## 2. Pre-flight: kiểm tra network conflict

Lab dùng subnet **`192.168.56.0/24`** (host-only network). Nếu subnet này đã được dùng bởi VPN, Docker, hay một host-only network khác, `vagrant up` sẽ fail hoặc VM không reach được nhau.

### Cách check trước khi `vagrant up`

**Windows (PowerShell):**

```powershell
route print | Select-String "192.168.56"
Get-NetIPAddress | Where-Object { $_.IPAddress -like "192.168.56.*" }
```

**macOS / Linux:**

```bash
ip route | grep 192.168.56     # Linux
netstat -nr | grep 192.168.56  # macOS
```

**Docker (mọi OS):**

```bash
docker network ls
docker network inspect <net-name> | grep -i subnet
```

### Nếu phát hiện conflict

Có 3 cách xử lý:

1. **Tắt nguồn xung đột** (VPN client, Docker network) trong session lab.
2. **Đổi subnet của lab**: edit cả 4 IP `192.168.56.10/20/21/30` trong:
   - [Vagrantfile](../Vagrantfile)
   - [ansible/inventory.yml](../ansible/inventory.yml)
   - [Makefile](../Makefile) (`WAZUH_IP`)
   - [scripts/run-session.py](../scripts/run-session.py) (`DEFAULTS`)
   - [scripts/injects/session-001.yml](../scripts/injects/session-001.yml) (các IP trong `command:`)
3. **Đổi tool xung đột**: nếu Docker tạo bridge ở 192.168.56.x, sửa `daemon.json` đặt `default-address-pools` khác.

> Cách 1 đơn giản nhất. Cách 2 chỉ làm khi 192.168.56.0/24 không đổi được phía kia.

---

## 2. Procedure step-by-step lần đầu

> **Quan trọng:** Trên host Windows, `make deploy` của Makefile sẽ fail vì Ansible không chạy native trên Windows. Workflow thực tế chia 2 giai đoạn: **Vagrant ở host** → **Ansible từ trong Kali VM**. Trên macOS/Linux có thể cài Ansible trực tiếp host và chạy `make deploy` một phát, nhưng cách qua Kali vẫn là canonical (đảm bảo môi trường giống nhau giữa các teammate).

### Bước 1 — `vagrant up` (chạy ở host) — ~30 phút lần đầu

Từ project root:

```bash
vagrant up
vagrant up --provider=vmware_desktop
```

Cái này tải 4 box (~6–10 GB), boot 4 VM, chạy provision script inline. Lần đầu rất chậm vì download box; lần sau ~5 phút.

**Xác nhận thành công:**

```bash
vagrant status
# Cả 4 VM phải ở state "running"
```

### Bước 2 — SSH vào Kali

```bash
vagrant ssh kali-attacker
```

Project root tự động được mount vào `/vagrant` bên trong Kali (Vagrant synced folder mặc định).

### Bước 3 — Bootstrap Kali thành Ansible control node (chạy trong Kali)

```bash
bash /vagrant/bootstrap-kali-control.sh
```

Script này (xem [bootstrap-kali-control.sh](../bootstrap-kali-control.sh)):

- Cài Ansible, Python deps (`pywinrm`, `pyyaml`, `requests`), `jq`, `make`
- Auto-detect provider VirtualBox vs VMware → patch `ansible/inventory.yml` đúng path private key
- Ping test 4 VM, ansible ping Linux + WinRM ping Windows

Kết thúc thành công bạn sẽ thấy `✓ Bootstrap hoàn tất.`

### Bước 4 — Run Ansible playbook (vẫn trong Kali)

```bash
cd /vagrant/ansible && ansible-playbook -i inventory.yml site.yml
```

Cái này cấu hình:

- `wazuh-aio`: Wazuh Manager + Indexer + Dashboard, custom rules
- `lin-ep-01`: auditd + Wazuh agent, enroll vào manager
- `win-ep-01`: Sysmon + ART + Wazuh agent + helper PowerShell scripts
- `kali-attacker`: Caldera (--insecure mode)

Lần chạy đầu ~15–20 phút.

**Xác nhận:** cuối playbook block `Post-deploy verification` sẽ list agents enrolled. Phải thấy 2 agent (Linux + Windows) status `Active`.

### Bước 5 — Snapshot baseline (chạy ở host)

Thoát Kali (`exit`), về host:

```bash
make snapshot
```

(Hoặc thủ công: `vagrant snapshot save <vm-name> clean-baseline --force` cho từng VM.)

Cái này tạo snapshot tên `clean-baseline` cho cả 4 VM. Sau mỗi training session, dùng `make reset` để revert về state này — đảm bảo session sau bắt đầu từ môi trường sạch giống hệt.

> **Bắt buộc làm Bước 5 trước khi chạy session đầu tiên.** Không có baseline thì không revert được, và artefact của session sẽ tích luỹ qua thời gian, làm hỏng ground truth của session sau.

### Tổng kết workflow

```
host    │ vagrant up                              # bước 1
host    │ vagrant ssh kali-attacker               # bước 2
kali    │ bash /vagrant/bootstrap-kali-control.sh # bước 3
kali    │ cd /vagrant/ansible
kali    │ ansible-playbook -i inventory.yml site.yml  # bước 4
kali    │ exit
host    │ make snapshot                           # bước 5
```

Sau đó dùng `make session SESSION_ID=001` (chạy ở host nếu Python + deps có; hoặc trong Kali) để chạy training session đầu tiên.

> **Lab đã chạy → cần URL Wazuh / Caldera, password admin, cách RDP vào Windows endpoint?** → [USER-GUIDE.md](USER-GUIDE.md).

---

## 3. Troubleshooting

Toàn bộ phần xử lý sự cố đã tách ra file riêng: **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)**.

Index nhanh các vấn đề hay gặp:

| Triệu chứng | Mục trong TROUBLESHOOTING |
|---|---|
| `vagrant up win-ep-01` báo `WSManFault Code=2150859113` / "network connection types … set to Public" | [§1.1](TROUBLESHOOTING.md#11-winrm-set-wsmanquickconfig-fail--code2150859113-public-network-profile) |
| `Timed out while waiting for the machine to boot` cho `win-ep-01`, hoặc `WinRM ping fail` | [§1.2](TROUBLESHOOTING.md#12-winrm-timeout--win-ep-01-không-respond) |
| Wazuh Dashboard tab Agents trống / `agent_control -l` không thấy endpoint | [§2](TROUBLESHOOTING.md#2-wazuh-agent-không-enroll) |
| `localhost:8888` (Caldera UI) không vào được | [§3](TROUBLESHOOTING.md#3-caldera-ui-không-vào-được-port-8888) |
| Cần biết log của thành phần X ở đâu | [§4](TROUBLESHOOTING.md#4-logs-ở-đâu) |
| Khi nào phải `make reset` / `vagrant destroy` chạy lại từ đầu | [§5](TROUBLESHOOTING.md#5-khi-nào-cần-chạy-lại-từ-đầu) |

> Quy tắc khi gặp lỗi: tìm root-cause trong TROUBLESHOOTING.md trước → fix theo hướng dẫn → nếu vẫn không match triệu chứng, mở issue (kèm context như note ở cuối TROUBLESHOOTING.md).
