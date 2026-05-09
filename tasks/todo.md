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

## Notes

- Update file này sau mỗi lần test, đánh dấu ☑ những item đã pass
- Nếu phát hiện bug khi test → ghi vào `tasks/lessons.md` để session sau không tái phạm
- Phần "Điểm chắc chắn cần fix" là dự đoán based on experience, có thể có thêm issue lúc test thật
