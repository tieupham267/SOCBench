# SOCBench TODO

> File theo dõi việc cần làm sau, đặc biệt là phần đã code ra nhưng **chưa test với env thật**.

---

## ☐ Test XCP-ng path (Terraform + Packer)

**Status:** Code skeleton đã viết xong session 2026-05-08, chưa test với XCP-ng pool thật.

**Files đã tạo:**
- [docs/INSTALL-XCPNG.md](../docs/INSTALL-XCPNG.md)
- [terraform/](../terraform/) — main.tf, variables.tf, outputs.tf, locals.tf, inventory.tpl, cloud-init/linux.yaml.tpl, README.md, 2 file example tfvars
- [packer/](../packer/) — 3 .pkr.hcl + variables.pkr.hcl + http/ (Ubuntu autoinstall, Windows autounattend, Kali preseed) + scripts/win/{01..04}.ps1 + README.md
- [Makefile](../Makefile) — thêm 7 target: tf-init, tf-deploy, tf-destroy, tf-output, packer-init, packer-build-{ubuntu,windows,kali,all}
- [README.md](../README.md) — section "Deployment options"

### Prereq trước khi test

- [ ] Chuẩn bị XCP-ng pool 8.2+ với ít nhất 1 host
- [ ] Cài Xen Orchestra Community Edition, tạo API token
- [ ] Upload 3 ISO vào ISO SR: Ubuntu 22.04 server, Windows 10 eval, Kali rolling
- [ ] Cài Packer 1.10+ và Terraform 1.6+ trên ops machine
- [ ] Tạo SSH key pair dành riêng cho SOCBench (`~/.ssh/socbench_ed25519`)

### Pipeline test theo thứ tự (smallest blast radius first)

- [ ] **Step 1:** `make tf-init` — kiểm tra provider `vatesfr/xenorchestra` load OK
- [ ] **Step 2:** `make packer-init` — kiểm tra plugin `ddelnano/xenserver` load OK
- [ ] **Step 3:** Build template đơn giản nhất trước:
  - [ ] `make packer-build-ubuntu` (~15 phút)
  - Verify trong XO UI → Templates → có `socbench-ubuntu-2204`
  - Debug nếu fail: thường là sai ISO path, network UUID, SR UUID, hoặc autoinstall preseed
- [ ] **Step 4:** Build Kali template (~20 phút)
  - [ ] `make packer-build-kali`
- [ ] **Step 5:** Build Windows template (~40 phút, dễ fail nhất)
  - [ ] `make packer-build-windows`
  - Có thể cần tune autounattend.xml partition layout nếu disk size khác 40GB
  - WinRM timeout có thể cần tăng lên 3h
- [ ] **Step 6:** Test Terraform apply với **1 VM thôi** trước (comment out 3 VM còn lại trong main.tf):
  - [ ] `make tf-deploy LAB_ID=test`
  - Verify VM xuất hiện trong XO + ping được IP static
- [ ] **Step 7:** Uncomment full 4 VM, apply lại
- [ ] **Step 8:** SSH vào Kali → bootstrap → ansible-playbook → verify Wazuh agents enroll
- [ ] **Step 9:** Test 2 tenancy mode:
  - [ ] Per-analyst: tạo 2 workspace song song (alice + bob), verify network isolation
  - [ ] Shared: verify CIDR fallback về 192.168.56.0/24
- [ ] **Step 10:** `make tf-destroy LAB_ID=test` — verify cleanup sạch

### Điểm chắc chắn cần fix khi test

1. **ISO checksums** — hiện tất cả set `"none"`. Set SHA256 thật từ trang download chính chủ (Ubuntu/MS/Kali).
2. **`xenorchestra_network` resource args** — version provider có thể đổi tên field `pif_id` ↔ `vlan` ↔ `bridge`. Verify với version thực qua `terraform providers schema -json`.
3. **`xenorchestra_vm.network` block** — `ipv4_addresses` có thể không support trực tiếp; có thể phải dùng cloud-init network-config thay vì.
4. **Packer xenserver plugin connection args** — `remote_host` extract từ ws URL có thể không đúng format. Có thể cần `xenserver_url` riêng.
5. **Windows licensing** — autounattend dùng generic eval key W269N-WFGWX-YVC9B-4J6C9-T83GX. Sau 90 ngày phải rearm (`slmgr /rearm`) hoặc rebuild.
6. **Sysprep** — hiện disabled trong `04-cleanup.ps1`. Nếu cần spawn nhiều instance từ 1 template thì phải bật sysprep generalize, kèm unattend cho specialize pass.

### Câu hỏi mở chưa quyết

- [ ] Multi-host pool: VM placement strategy? (default = let XCP-ng decide vs pin host)
- [ ] Storage pattern: VM SR thin-provisioned hay full-provision? (impact disk space khi nhiều lab song song)
- [ ] DNS: lab có cần internal DNS server không, hay /etc/hosts đủ? (hiện inject schedules dùng IP cứng)
- [ ] Snapshot strategy: snapshot mỗi VM riêng lẻ hay snapshot whole-lab atomically? (XO có support snapshot multi-VM transactionally không?)
- [ ] xo-cli vs Terraform cho snapshot lifecycle: nên dùng tool nào để tránh state divergence?

---

## ☐ Test local Vagrant path (full end-to-end)

**Status:** User đang trong quá trình setup VMware Workstation + Vagrant VMware Utility (session 2026-05-08).

- [ ] Cài Vagrant VMware Utility (MSI, cần admin) — xem [docs/INSTALL.md](../docs/INSTALL.md#step-2-vagrant-vmware-utility-binary-hashicorp-cần-admin)
- [ ] `vagrant up --provider=vmware_desktop`
- [ ] `vagrant ssh kali-attacker` → `bash /vagrant/bootstrap-kali-control.sh`
- [ ] `cd /vagrant/ansible && ansible-playbook -i inventory.yml site.yml`
- [ ] `make snapshot`
- [ ] `make session SESSION_ID=001`
- [ ] `make score SESSION_ID=001 ANSWERS=scripts/sample-analyst-answers.csv`
- [ ] Mở scorecard HTML, verify confusion matrix render đúng

---

## ☐ End-to-end QA test — đảm bảo đủ chất lượng để sử dụng

**Status:** Sau session 2026-05-10 đã fix 2 vấn đề lớn (WinRM provisioner hang vì `Set-NetConnectionProfile` + win-ep-01 idle-suspend trước khi Ansible chạy). Cần test lại từ ĐẦU đến CUỐI trên clean state để xác nhận không còn regression và lab đủ chất lượng phát cho analyst dùng.

**Mục tiêu:** Đi đủ vòng `vagrant destroy → vagrant up → ansible-playbook → smoke test → snapshot/session/score` mà không cần can thiệp tay, không có failure trong PLAY RECAP, các feature chính vận hành đúng spec.

### Pre-conditions

- [ ] `vagrant destroy -f` toàn bộ 4 VM, xoá `.vagrant/` để chắc chắn clean state
- [ ] Confirm host có đủ RAM (~20GB cho 4 VM) + disk (>40GB free) trước khi up
- [ ] Backup lại Vagrantfile + ansible/ hiện tại (git commit trước khi test, để rollback nhanh nếu hỏng)

### Phase 1 — Vagrant up (boot order fix)

- [ ] `vagrant up` (không arg) → verify thứ tự boot LÀ: wazuh-aio → lin-ep-01 → kali-attacker → win-ep-01 (win cuối)
- [ ] win-ep-01 provisioner 1 (set static IP) chạy gọn, không hang trên `Set-NetConnectionProfile`
- [ ] win-ep-01 provisioner 2 báo `Profile {GUID}: Category 0 -> 1 (Private)` + `WinRM already running, skipping Enable-PSRemoting`
- [ ] Sau khi xong, `vagrant status` → cả 4 VM `running`
- [ ] Từ host: `Test-NetConnection 192.168.56.20 -Port 5985` → True (Windows reachable trên IP private)

### Phase 2 — Ansible play 0 (power fix chạy đầu)

- [ ] `vagrant ssh kali-attacker -c "cd /vagrant/ansible && ansible-playbook -i inventory.yml site.yml"`
- [ ] Verify trong output: play đầu tiên là `Windows endpoints — power management`, KHÔNG phải `Wazuh All-in-One Manager`
- [ ] 2 task power chạy thành công (`powercfg /change ... 0` và `powercfg -h off`)
- [ ] win-ep-01 KHÔNG xuất hiện ở `unreachable=1` ở bất kỳ play nào sau đó

### Phase 3 — Full PLAY RECAP success

- [ ] PLAY RECAP cuối cùng: tất cả host `failed=0` và `unreachable=0`
- [ ] `wazuh-aio`: ít nhất 11 ok (như session 2026-05-09)
- [ ] `lin-ep-01`: ít nhất 11 ok
- [ ] `win-ep-01`: > 0 ok (không còn 0 ok như lần trước)
- [ ] `kali-attacker`: ok cho cả role kali-attacker + persistent-agent
- [ ] Post-deploy verification play in ra danh sách agent đã enroll vào Wazuh manager (cả Linux + Windows)

### Phase 4 — Smoke test feature chính

- [ ] Vào Wazuh Web UI (`https://localhost:8443`) → login → Agents → thấy 2 agent (lin-ep-01 + win-ep-01) status `Active`
- [ ] Vào Caldera UI (`http://localhost:8888`) → có sandcat agent của Linux + Windows endpoint check-in
- [ ] `make snapshot` → chạy không lỗi, snapshot xuất hiện trong VMware
- [ ] `make session SESSION_ID=qa-001` → run-session.py inject xong, có log
- [ ] `make score SESSION_ID=qa-001 ANSWERS=scripts/sample-analyst-answers.csv` → scorecard HTML render
- [ ] Mở scorecard, confusion matrix có data đúng

### Phase 5 — Regression / robustness

- [ ] `vagrant halt` toàn bộ → `vagrant up` lại → static IP của win-ep-01 vẫn 192.168.56.20 (provisioner `run: "always"` re-apply)
- [ ] Re-run `ansible-playbook site.yml` lần 2 → idempotent (changed=0 hoặc rất ít, không có failure mới)
- [ ] Để win-ep-01 idle 30 phút sau khi power-fix chạy → `Test-NetConnection 192.168.56.20 -Port 5985` vẫn True (không suspend)
- [ ] Test với `--tags power` chỉ → chỉ play 0 chạy, không động vào role khác

### Sign-off — đủ chất lượng để sử dụng

- [ ] Tất cả checkbox phía trên đều ☑
- [ ] Update [docs/USER-GUIDE.md](../docs/USER-GUIDE.md) + [docs/INSTALL.md](../docs/INSTALL.md) nếu phát hiện bước nào trong tài liệu lệch với reality
- [ ] Update [tasks/lessons.md](lessons.md) nếu test phát hiện gotcha mới
- [ ] Tag git một version mốc (`v0.1-qa-pass` hoặc tương tự) để analyst clone về dùng

---

## Notes

- Update file này sau mỗi lần test, đánh dấu ☑ những item đã pass
- Nếu phát hiện bug khi test → ghi vào `tasks/lessons.md` để session sau không tái phạm
- Phần "Điểm chắc chắn cần fix" là dự đoán based on experience, có thể có thêm issue lúc test thật
