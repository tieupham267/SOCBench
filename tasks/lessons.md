# Lessons — SOCBench

Sổ ghi pattern đã sai để không tái phạm. Project-specific.

---

## Wazuh: agent version phải ≤ manager version

**Sai gì:** Linux endpoint role cài `wazuh-agent` từ apt repo `4.x stable main` không pin version → kéo về latest (4.14.5), trong khi manager là 4.9.x (cài từ `wazuh-install.sh` trong `/4.9/`). Wazuh chặn hard với error:
```
ERROR: Agent version must be lower or equal to manager version (from manager)
```
Agent retry enrollment loop vô tận, không bao giờ xuất hiện trên dashboard.

**Quy tắc:**
1. **Manager là source of truth cho version.** Mọi agent (Linux MSI Windows) phải pin đúng version manager.
2. **Không hardcode version** trong từng role. Đọc dynamic qua `wazuh-control info -v` → set fact `wazuh_version` ở play đầu site.yml → truyền cho endpoint plays via `vars`.
3. **Linux**: `apt: name=wazuh-agent={{ wazuh_version }}-1 allow_downgrade=true` + `dpkg_selections selection=hold` để apt không tự upgrade lần sau.
4. **Windows**: URL MSI parametrize `wazuh-agent-{{ wazuh_version }}-1.msi`, uninstall trước nếu detect version mismatch.

**Cách verify nhanh:**
- Trên manager: `/var/ossec/bin/agent_control -l` phải list đủ tất cả endpoint.
- Trên agent: `tail /var/ossec/logs/ossec.log` không có dòng `Agent version must be lower or equal`.

---
