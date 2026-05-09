# SOCBench — TP Hunting Guide

> Write-up chi tiết cho việc tìm các case **True Positive** trong SOCBench.
> Phục vụ 2 đối tượng:
> - **Phần I — Playbook cho analyst** đang chạy session 001/002, cần biết "tôi mở Wazuh xong rồi sao?"
> - **Phần II — Detection internals** cho người viết session mới hoặc debug rule.

> Đọc trước: [USER-GUIDE.md §2.1](USER-GUIDE.md#21-wazuh-dashboard-https1921685610) (login Wazuh) và [USER-GUIDE.md §4.4](USER-GUIDE.md#44-training-session) (cách chạy `make session`).

---

## 0. Bối cảnh — TP nghĩa là gì trong lab này

Trong context SOCBench:

- **TP (True Positive)** = inject thực sự là attack behavior. Atomic Red Team test thực thi technique theo MITRE ATT&CK. Ground truth label `TP`. Khi analyst escalate đúng → +1 TP cho confusion matrix ([scripts/score-session.py:62](../scripts/score-session.py#L62)).
- **FP look-alike** = inject sinh telemetry giống TP nhưng intent benign (admin tooling). Ground truth label `FP`. Mục đích: ép analyst phân biệt context, không pattern-match alert.
- **NOISE** = background activity (vuln scan, apt update). Không scored.

Mỗi TP có `lookalike_pair` trỏ tới FP twin. Ví dụ session 001 INJ-002 (TP T1059.001) ↔ INJ-001 (FP encoded-ps) — cùng trigger Wazuh rule 100100, khác nhau ở **payload sau decode** + **parent process** + **outbound network**.

> **Insight quan trọng**: Wazuh rule fires cho **cả TP và FP** trong cùng 1 cặp. Rule không phân biệt được — analyst phải. Nhiệm vụ của lab là dạy analyst nhìn ngoài alert headline.

---

# Phần I — Analyst Playbook

## 1. Workflow chung khi nhận session

```
┌─────────────────────────────────────────────────────────────┐
│  T+0     make session SESSION_ID=001 chạy trên Kali         │
│  T+0..60 Inject từng cái theo schedule                       │
│  T+60    Session end, ground truth + alerts JSON ghi ra     │
│  T+60+   Analyst triage qua Wazuh Dashboard                 │
│          → Fill analyst-answers/<name>.csv                   │
│          → make score → scorecard HTML                       │
└─────────────────────────────────────────────────────────────┘
```

**Trong khi session đang chạy** (live triage): mở Wazuh Dashboard và watch alerts realtime. Đây là chế độ "as if production" — analyst phản ứng ngay khi alert đến.

**Sau khi session end** (forensic mode): có thể tail [`/var/ossec/logs/alerts/alerts.json`](../docs/USER-GUIDE.md#43-endpoint-logs) hoặc query Discover trong time range cụ thể.

### 1.1. Bước 1 — Set up dashboard view

1. Login Wazuh Dashboard: <https://192.168.56.10> với `admin` / *(xem `wazuh-aio:/root/wazuh-credentials.txt`)*.
2. Sidebar → **Threat Hunting → Security events**.
3. Time picker (góc trên phải) → **Last 1 hour** (hoặc set absolute time matching session window).
4. Filter chip: `agent.name : win-ep-01` để loại noise từ Linux endpoint và manager self.

### 1.2. Bước 2 — Triage flow cho mỗi alert

Mỗi alert hiện ra, áp dụng decision tree **5 câu hỏi**:

| # | Câu hỏi | Tool / Field cần check |
|---|---------|------------------------|
| 1 | **Process gì?** | `data.win.eventdata.image` |
| 2 | **Parent là gì?** | `data.win.eventdata.parentImage` |
| 3 | **Cmdline đầy đủ?** | `data.win.eventdata.commandLine` |
| 4 | **Path target nằm ở đâu?** | Extract từ cmdline: System32/Program Files vs Temp/AppData |
| 5 | **Có outbound network / file write / child process bất thường không?** | Pivot sang Sysmon EID 3 (network) / EID 11 (file create) / EID 1 (process spawn) trong window 30s |

3/5 câu trả lời lệch khỏi pattern admin → escalate TP.

### 1.3. Bước 3 — Pivot từ alert sang Discover

Khi alert có rule custom (100100-100109), description ngắn không đủ — bấm **View raw event** hoặc click vào **Discover** với KQL:

```
data.win.eventdata.commandLine : *<keyword>*
and agent.name : "win-ep-01"
and @timestamp >= "<inject_start>" and @timestamp <= "<inject_start+30s>"
```

Window 30s sau inject trigger là vùng quan tâm — tránh nhiễu từ inject khác.

### 1.4. Bước 4 — Cross-check Sysmon trên endpoint

Khi không chắc rule có fire đúng không, login trực tiếp Windows endpoint:

```powershell
# Từ host, dùng WinRM (xem USER-GUIDE.md §3.3)
$cred = Get-Credential vagrant
Enter-PSSession -ComputerName 192.168.56.20 -Credential $cred -Authentication Basic

# Trong session
Get-WinEvent -LogName "Microsoft-Windows-Sysmon/Operational" -MaxEvents 100 |
    Where-Object {$_.TimeCreated -gt (Get-Date).AddMinutes(-5)} |
    Format-List TimeCreated, Id, Message
```

Field map quan trọng:

| Sysmon EID | Sự kiện | Dùng khi |
|---|---|---|
| 1 | Process creation | Mọi inject execution-based |
| 3 | Network connection | T1071.001, T1197 (BITS download) |
| 7 | Image loaded | T1218.011 (rundll32 abuse) |
| 10 | ProcessAccess | T1003.001 (LSASS access) |
| 11 | File create | T1140 (certutil decode), T1197 |
| 13 | Registry value set | T1547.001, T1112 |

### 1.5. Bước 5 — Fill `analyst-answers/<name>.csv`

Format ([scripts/sample-analyst-answers.csv](../scripts/sample-analyst-answers.csv)):

```csv
inject_id,verdict,timestamp_triaged,notes
INJ-002,TP,2026-05-15T09:14:45+07:00,"PS có FromBase64String + IEX. Outbound TCP. Encoded malicious."
```

- **verdict**: `TP` | `FP` | `SUSPICIOUS`. `SUSPICIOUS` đếm như FN nếu thực tế là TP — chỉ dùng khi thực sự không quyết được.
- **timestamp_triaged**: thời điểm bạn quyết verdict — dùng để tính MTTT.
- **notes**: lý do — quan trọng cho debrief hơn là verdict, vì sai 1 inject mà có lý do hợp lý vẫn học được.

---

## 2. Per-TP Analyst Playbook — Session 001

5 TP cho Tier 1 trainee. Cover Execution / Persistence / Credential Access / C2.

### 2.1. INJ-002 — T1059.001 PowerShell encoded malicious

**Rule fire:** `100100` (level 10) — *Atomic Lab: PowerShell encoded command*
**FP pair:** INJ-001 (cùng rule fire — encoded-ps lookalike)
**Difficulty:** medium
**Atomic test:** `T1059.001` test #10 — PowerShell Fileless Script Execution

**Cmdline pattern khi fire (trong cả TP và FP):**
```
powershell.exe -NoProfile -EncodedCommand <base64>
```

**Decision tree TP vs FP:**

| Tiêu chí | TP (INJ-002) | FP (INJ-001) |
|---|---|---|
| Decode base64 payload | Chứa `FromBase64String` + `IEX` (double-encoded) | Chứa `Get-Service` cmdlet hợp lệ |
| Parent process | `WmiPrvSE.exe` hoặc winrm host service | `explorer.exe` (interactive admin) |
| Child spawn | Có thể spawn `cmd.exe` hoặc network call | None |
| Outbound network | Có TCP connect ra non-standard port | None |

**Cách decode để verify:**
```powershell
$encoded = "<paste base64 từ commandLine field>"
[System.Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded))
```

Nếu output tiếp tục thấy `FromBase64String` trong inner script → TP. Nếu là cmdlet sạch như `Get-Service` → FP.

**KQL pivot trong Discover:**
```
rule.id : "100100" and data.win.eventdata.commandLine : *EncodedCommand*
```

**Kết luận verdict:** Quyết TP nếu inner payload có `FromBase64String|IEX|Invoke-Expression`. FP nếu inner payload là cmdlet read-only (`Get-*`, `Export-*`, `Select-*`).

---

### 2.2. INJ-004 — T1053.005 Scheduled Task persistence

**Rule fire:** `100102` (level 9) — *Atomic Lab: Scheduled task created via schtasks*
**FP pair:** INJ-003 (sched-task lookalike — robocopy backup)
**Difficulty:** medium
**Atomic test:** `T1053.005` test #1 — Scheduled Task Startup Script

**Cmdline pattern (cả TP và FP):**
```
schtasks.exe /Create /TN <name> /TR <target> /SC <schedule> ...
```

**Decision tree TP vs FP:**

| Tiêu chí | TP (INJ-004) | FP (INJ-003) |
|---|---|---|
| Target binary `/TR` | Binary trong `%TEMP%` hoặc `C:\Tools\AtomicRedTeam\` | `C:\Windows\System32\robocopy.exe` (MS signed) |
| Schedule pattern `/SC` | `ONSTART` hoặc `ONLOGON` (chạy ngay) | `DAILY /ST 02:00` (batch operations style) |
| Task name `/TN` | Generic / random / atomic-prefix | Tên có ý nghĩa (`BackupLogsDaily`) |
| `/RU` user context | `SYSTEM` (privilege escalation) | `SYSTEM` cho service task hợp lệ |

> **Bẫy:** `/RU SYSTEM` xuất hiện ở cả 2 — đừng dùng nó làm tiêu chí phân biệt.

**Pivot kiểm tra binary signature:**
```powershell
# Trong PSSession win-ep-01
Get-AuthenticodeSignature "C:\Windows\System32\robocopy.exe"  # FP target
# StatusMessage: "Signature verified. Microsoft Windows" → MS signed
```

**Cross-check EID 4698 (Windows Security log):**
```
event.code : 4698 and data.win.eventdata.taskName : *
```

EID 4698 = "A scheduled task was created" — cho cả task name + target full path.

**Verdict:** TP nếu target binary nằm ngoài `System32`/`Program Files` HOẶC binary unsigned. FP nếu target là MS-signed system tool + schedule pattern là maintenance window.

---

### 2.3. INJ-006 — T1547.001 Registry Run key persistence

**Rule fire:** `100103` (level 10) — *Atomic Lab: Registry Run key modified*
**FP pair:** INJ-005 (run-key lookalike — VPN tray install)
**Difficulty:** hard
**Atomic test:** `T1547.001` test #1 — Reg Key Run

**Cả 2 inject đều ghi vào `\CurrentVersion\Run` → cùng fire rule 100103.**

**Decision tree:**

| Tiêu chí | TP (INJ-006) | FP (INJ-005) |
|---|---|---|
| Hive | `HKCU\...\Run` (current user, không cần admin) | `HKLM\...\Run` (machine-wide, cần admin) |
| Value path | `%TEMP%\<random>.exe` hoặc atomic test artifact | `C:\Program Files\CompanyVPN\vpn-tray.exe` |
| Binary signature | Unsigned | Signed (giả định bởi vendor VPN) |
| Path writability | User có quyền write | Chỉ admin/installer write |

**Pivot Sysmon EID 13 (registry value set):**
```
event.code : 13 and data.win.eventdata.targetObject : *Run*
```

Field cần check:
- `targetObject` → full registry path
- `details` → value (path tới executable)
- `image` → process nào ghi (powershell.exe trong cả 2 case)

**Bonus check:** Sau khi đặt key, có file Sysmon EID 11 nào tạo `.exe` trong `%TEMP%` không? Nếu có → khả năng TP cao vì đó là payload drop pattern.

**Verdict:** TP nếu target executable nằm trong user-writable path (`%TEMP%`, `%APPDATA%`, `Downloads`) HOẶC unsigned. FP nếu target ở `Program Files` + signed publisher.

---

### 2.4. INJ-008 — T1003.001 LSASS memory dump (CRITICAL)

**Rule fire:** `100101` (level 13 — **CRITICAL**) — *Atomic Lab: LSASS memory dump attempt*
**FP pair:** Không có pair — đây là pure TP, không có lookalike trong session 001.
**Difficulty:** medium
**Atomic test:** `T1003.001` test #1 — Dump LSASS via comsvcs.dll

**Cmdline pattern (signature đặc trưng):**
```
rundll32.exe C:\Windows\System32\comsvcs.dll, MiniDump <lsass_pid> <output_path> full
```

**Tại sao đây là pure TP:**
Pattern `rundll32 + comsvcs.dll + MiniDump` không xuất hiện trong workflow admin hợp lệ. `comsvcs.dll` có hàm export `MiniDump` nhưng không được Microsoft document cho admin tooling — chỉ dùng bởi credential dumping tool.

**Verify chains:**
1. **Sysmon EID 1**: process creation rundll32 với cmdline trên.
2. **Sysmon EID 10** (ProcessAccess): rundll32 mở handle vào `lsass.exe` với `GrantedAccess: 0x1FFFFF` (PROCESS_ALL_ACCESS).
3. **Sysmon EID 11** (FileCreate): output file `.dmp` rớt vào path target.

**KQL all-in-one:**
```
data.win.eventdata.commandLine : (*comsvcs.dll* and *MiniDump*)
```

**Verdict:** Luôn luôn TP. Khi thấy → escalate ngay, mức độ ưu tiên cao nhất, có thể credentials đã bị compromise.

> **Lưu ý lab:** Atomic test này có `elevation_required: true` → cần `LocalAccountTokenFilterPolicy=1` (xem [USER-GUIDE.md §4.4](USER-GUIDE.md#44-training-session) prerequisite). Nếu rule không fire trong session, kiểm tra prereq này trước khi nghi ngờ rule.

---

### 2.5. INJ-010 — T1071.001 HTTP C2 communication

**Rule fire:** `100104` (level 8) — *Atomic Lab: Suspicious HTTP outbound from shell*
**FP pair:** Không có lookalike trực tiếp; INJ-009 (apt update Linux) là noise đối chứng nhẹ
**Difficulty:** medium
**Atomic test:** `T1071.001` test #1 — Application Layer Protocol HTTP

**Rule trigger condition** ([local_rules.xml:50-58](../ansible/roles/wazuh-manager/files/local_rules.xml#L50-L58)):
- Sysmon EID 3 (network connection) từ `powershell.exe | cmd.exe | curl.exe`
- Destination port `80 | 8080 | 8888`

**Pivot Sysmon EID 3 fields:**

| Field | Ý nghĩa |
|---|---|
| `image` | Process source (PowerShell) |
| `destinationIp` | IP đích — match với Caldera (192.168.56.30) hay external? |
| `destinationPort` | Port — non-standard/unsigned port = suspicious |
| `destinationHostname` | Domain (nếu DNS resolved) |

**KQL:**
```
event.code : 3
and data.win.eventdata.image : *powershell*
and data.win.eventdata.destinationPort : (80 or 8080 or 8888)
```

**Decision tree:**

| Tiêu chí | TP signal | Benign signal |
|---|---|---|
| Destination | IP private không phải gateway / Caldera C2 IP | CDN, vendor domain (microsoft.com, ubuntu.com) |
| User-Agent | Generic / Mozilla/5.0 (PowerShell) | Vendor-specific (Windows-Update-Agent) |
| Frequency | Single beacon / regular interval | Burst rồi dừng |
| Process tree | PS spawned từ Office macro / WMI | PS spawned từ explorer (interactive) |

**Verdict:** TP nếu destination là Caldera IP (`192.168.56.30:8888`) hoặc external IP non-Microsoft từ shell process. FP-ish nếu destination là *.ubuntu.com / *.microsoft.com.

---

## 3. Per-TP Analyst Playbook — Session 002 (LOLBin Discrimination)

Session 002 khó hơn session 001 vì **binary trùng 100% giữa TP và FP** — analyst phải decision tree dựa trên cmdline args, path, signature.

> **⚠️ Detection gap đã biết** ([local_rules.xml](../ansible/roles/wazuh-manager/files/local_rules.xml)): session-002.yml expects rule IDs `100110` (T1047), `100111` (T1197), `100112` (T1140), `100113` (T1218.011) — nhưng `local_rules.xml` chỉ có tới `100109`. Rule cho T1218.011 hiện là `100105` (không match expected). Cho 4 LOLBin của session 002, alert có thể chỉ fire ở rule Sysmon generic (rule_id `92052`) chứ không có description chuyên biệt. → **Phải pivot sang Discover + KQL** thay vì dựa vào Security Events feed.

### 3.1. INJ-002 — T1047 WMI process call create

**Rule expected:** `100110` (chưa có trong rules) — fallback: `92052` Sysmon EID 1
**FP pair:** INJ-001 (wmi-query inventory)
**Difficulty:** medium
**Atomic test:** `T1047` test #1 — WMI Reconnaissance / Process Create

**Cmdline pattern khác biệt (đây là chìa khóa):**

| TP (INJ-002) | FP (INJ-001) |
|---|---|
| `wmic process call create "calc.exe"` | `wmic computersystem get model,name /format:list` |
| `wmic /node:remote process call create ...` | `wmic os get caption,version /format:list` |
| Verb = `CALL CREATE` (execution) | Verb = `GET` (read-only query) |

**Process tree signature TP:**
- `wmic.exe` → trigger → **WMI Provider Host (`WmiPrvSE.exe`) spawn child process**
- Child process (e.g., `calc.exe`, `notepad.exe`) có parent là `WmiPrvSE.exe`, không phải `explorer.exe`

**KQL chính xác:**
```
data.win.eventdata.commandLine : (*wmic* and *process* and *call* and *create*)
```

**Cross-check process tree:**
```
data.win.eventdata.parentImage : *WmiPrvSE.exe*
and not data.win.eventdata.image : *svchost*
```

**Verdict:** TP nếu cmdline có verb `call create` (execution primitive) HOẶC có process child với parent `WmiPrvSE.exe`. FP nếu chỉ có `get` verb + output đi vào `/format:csv|list`.

---

### 3.2. INJ-004 — T1197 BITS download payload

**Rule expected:** `100111` (chưa có) — fallback: Sysmon EID 3 + EID 11
**FP pair:** INJ-003 (bitsadmin metadata từ aka.ms)
**Difficulty:** hard
**Atomic test:** `T1197` test #1 — BITS Download

**Cmdline pattern (cả 2 đều dùng `bitsadmin /transfer`):**

| Tiêu chí | TP (INJ-004) | FP (INJ-003) |
|---|---|---|
| Source URL | External non-Microsoft host (HTTP/HTTPS) | `aka.ms`, `*.microsoft.com` |
| Destination path | `%TEMP%\<file>.exe` | Cache folder, `.txt` extension |
| File extension downloaded | `.exe`, `.dll`, `.bat` | `.txt`, `.json`, `.cab` (metadata) |
| Post-download action | Có Sysmon EID 1 execute file vừa download | Không có execute follow-up |

**Multi-stage pivot:**

1. **Stage 1 — bitsadmin process creation (Sysmon EID 1):**
   ```
   data.win.eventdata.image : *bitsadmin*
   and data.win.eventdata.commandLine : (*transfer* or */Download*)
   ```

2. **Stage 2 — File create (Sysmon EID 11):** trong window 60s sau bitsadmin start
   ```
   event.code : 11
   and data.win.eventdata.targetFilename : (*.exe or *.dll)
   ```

3. **Stage 3 — Execute follow-up (Sysmon EID 1):** parent là gì?
   ```
   data.win.eventdata.parentImage : (*bitsadmin* or *svchost*)
   and data.win.eventdata.image : <file path từ stage 2>
   ```

Có cả 3 stage match → TP rất chắc. Chỉ stage 1 + URL aka.ms → FP.

**Verdict:** TP nếu pipeline `bitsadmin → file .exe drop → execute` đầy đủ. FP nếu chỉ download `.txt`/metadata từ Microsoft mirror, không có execution.

---

### 3.3. INJ-006 — T1140 certutil decode payload

**Rule expected:** `100112` (chưa có) — fallback: Sysmon EID 1 + EID 11
**FP pair:** INJ-005 (certutil decode CA cert)
**Difficulty:** hard
**Atomic test:** `T1140` test #1 — Deobfuscate via certutil

**Cmdline pattern (giống nhau):**
```
certutil.exe -decode <input.txt> <output>
```

**Decision tree theo extension output:**

| Output extension | Verdict baseline | Verify thêm |
|---|---|---|
| `.cer` / `.crt` / `.pem` | FP (cert trust store update) | Source có `BEGIN CERTIFICATE` marker không? |
| `.exe` / `.dll` / `.bat` / `.ps1` | **TP** — payload deobfuscation | Có execute follow-up không? |
| `.txt` / `.log` / `.json` | Suspicious | Decode thử để xem nội dung |

**KQL pivot:**
```
data.win.eventdata.commandLine : (*certutil* and *-decode*)
```

Sau đó parse cmdline để extract output path → search EID 11 cho file đó:
```
event.code : 11 and data.win.eventdata.targetFilename : *<output_path>*
```

**Bonus signal — execute follow-up:**
```
data.win.eventdata.parentImage : *certutil*
or data.win.eventdata.image : *<output_path>*
```

**Verdict:** TP nếu output là binary executable (`.exe|.dll|.bat`). FP nếu output là `.cer` + source file có cert PEM marker.

---

### 3.4. INJ-008 — T1218.011 Rundll32 abuse

**Rule fire:** `100105` (level 11) — *Atomic Lab: Rundll32 abuse*
**FP pair:** INJ-007 (rundll32-control-panel — DNS flush)
**Difficulty:** hard
**Atomic test:** `T1218.011` test #1 — Rundll32 execute via DLL

> **Lưu ý:** rule 100105 hiện trigger dựa trên cmdline pattern `(?i)javascript:|\.js,|http://|https://`. Atomic test #1 thuần load DLL từ disk có thể KHÔNG match regex này → rule không fire. Phải fallback sang Sysmon EID 7 (Image loaded).

**Decision tree:**

| Tiêu chí | TP (INJ-008) | FP (INJ-007) |
|---|---|---|
| DLL path | `%TEMP%\<random>.dll`, `%APPDATA%\...\evil.dll` | `C:\Windows\System32\dnsapi.dll` |
| DLL signature | Unsigned | Microsoft signed |
| Entrypoint | Random / undocumented | Documented API (`DnsFlushResolverCacheW`) |
| User write quyền vào DLL path | Có (user-writable) | Không (System32 protected) |

**Multi-source pivot:**

1. **Process creation (Sysmon EID 1):**
   ```
   data.win.eventdata.image : *rundll32.exe*
   ```

2. **Image load (Sysmon EID 7):** quan trọng nhất — cho biết DLL nào được load + signature
   ```
   event.code : 7 and data.win.eventdata.image : *rundll32.exe*
   ```
   Field cần check:
   - `imageLoaded` — full path DLL
   - `signed` — true/false
   - `signature` — publisher

3. **Path classification:** parse `imageLoaded` path
   - `\System32\` hoặc `\SysWOW64\` + signed → likely FP
   - `\Users\<x>\AppData\` hoặc `\Temp\` → likely TP

**Verdict:** TP nếu DLL nằm trong user-writable path HOẶC unsigned. FP nếu DLL ở System32 + Microsoft signed + entrypoint là API documented.

---

### 3.5. INJ-009 — T1003.001 LSASS dump (carry-over)

Giống y hệt **§2.4 INJ-008** của session 001. Lý do đặt cuối session 002:

- Session 002 có 4 inject với `rundll32.exe` (INJ-007 FP, INJ-008 TP, INJ-009 TP) — analyst dễ alert fatigue.
- Test xem analyst có còn phân biệt được pattern `rundll32 + comsvcs.dll + MiniDump` (CRITICAL) giữa nhiều noise rundll32 không.

**Verdict:** Như §2.4 — luôn TP. Đừng để noise của INJ-007/INJ-008 làm bạn bỏ qua INJ-009.

---

# Phần II — Detection Internals

> Phần này dành cho người viết session mới, debug rule, hoặc port lab sang SIEM khác.

## 4. Telemetry pipeline tổng quan

```
Atomic test / admin-lookalike (PowerShell trên win-ep-01)
       │
       ▼
Sysmon (driver + service)
       │ → ghi vào Microsoft-Windows-Sysmon/Operational
       ▼
Wazuh agent (ossec.conf <localfile> tail Sysmon channel)
       │ → forward qua TCP/1514 tới manager
       ▼
Wazuh manager
       │ → decode (rule 92052 = Sysmon EID 1, rule 92053 = EID 3, ...)
       │ → match if_sid trong custom rules 100100-100109
       │ → ghi vào /var/ossec/logs/alerts/alerts.json
       ▼
Wazuh Indexer (OpenSearch)
       │
       ▼
Dashboard (Discover, Security Events module)
```

**Key insight cho việc viết rule mới:**
- `if_sid 92052` = parent decoder cho Sysmon EID 1. Mọi process creation rule custom đều if_sid này.
- `if_sid 92053` = parent cho EID 3 (network).
- `if_sid 61609,61610` = registry value set/delete (từ Windows Security log channel).
- `if_sid 60106` = generic Windows Security log decoder.

## 5. Wazuh rule mapping — actual vs expected

| MITRE | Session | Expected rule | Actual rule (local_rules.xml) | Gap? |
|---|---|---|---|---|
| T1059.001 | 001 INJ-002 | 100100 | [100100](../ansible/roles/wazuh-manager/files/local_rules.xml#L8) | OK |
| T1003.001 | 001 INJ-008, 002 INJ-009 | 100101 | [100101](../ansible/roles/wazuh-manager/files/local_rules.xml#L19) | OK |
| T1053.005 | 001 INJ-004 | 100102 | [100102](../ansible/roles/wazuh-manager/files/local_rules.xml#L29) | OK |
| T1547.001 | 001 INJ-006 | 100103 | [100103](../ansible/roles/wazuh-manager/files/local_rules.xml#L40) | OK |
| T1071.001 | 001 INJ-010 | 100104 | [100104](../ansible/roles/wazuh-manager/files/local_rules.xml#L50) | OK |
| T1218.011 | 002 INJ-008 | **100113** | [**100105**](../ansible/roles/wazuh-manager/files/local_rules.xml#L61) | **ID mismatch** |
| T1136.001 | (catalog) | 100106 | [100106](../ansible/roles/wazuh-manager/files/local_rules.xml#L72) | OK |
| T1082 | (catalog) | 100107 | [100107](../ansible/roles/wazuh-manager/files/local_rules.xml#L82) | OK |
| T1105 | (catalog) | 100108 | [100108](../ansible/roles/wazuh-manager/files/local_rules.xml#L92) | OK |
| T1112 | (catalog) | 100109 | [100109](../ansible/roles/wazuh-manager/files/local_rules.xml#L102) | OK |
| **T1047** | 002 INJ-002 | **100110** | — | **Missing** |
| **T1197** | 002 INJ-004 | **100111** | — | **Missing** |
| **T1140** | 002 INJ-006 | **100112** | — | **Missing** |

**Action items (out of scope — chỉ note để fix sau):**
1. Thêm rule 100110 trigger trên `wmic.*process.*call.*create`.
2. Thêm rule 100111 trigger trên `bitsadmin.*transfer.*\.(exe|dll)$`.
3. Thêm rule 100112 trigger trên `certutil.*-decode` + post-condition check output extension.
4. Đổi rule T1218.011 từ ID 100105 → 100113, hoặc update session-002.yml expected_alerts.

## 6. Atomic test command-line reference

Atomic test nào được fire qua [run-inject.ps1](../ansible/roles/windows-endpoint/files/run-inject.ps1):

```powershell
Invoke-AtomicTest <technique> -TestNumbers <n> -CheckPrereqs -GetPrereqs
Invoke-AtomicTest <technique> -TestNumbers <n> -ExecutionLogPath C:\Lab\atomic-execution.log
```

Test command thực tế nằm trong YAML của Atomic Red Team repo (`atomic-red-team/atomics/<TID>/<TID>.yaml`). Mapping cho các test SOCBench dùng:

| Inject | Atomic test ID | Test # | Command (rút gọn) |
|---|---|---|---|
| 001 INJ-002 | T1059.001 | 10 | `powershell.exe -EncodedCommand <base64 chứa FromBase64String + IEX>` |
| 001 INJ-004 | T1053.005 | 1 | `schtasks /Create /TN AtomicTask /TR "<path to test artifact>" /SC ONSTART /RU SYSTEM /F` |
| 001 INJ-006 | T1547.001 | 1 | `reg add HKCU\...\Run /V Atomic /D "%TEMP%\art-<random>.exe" /F` |
| 001 INJ-008 | T1003.001 | 1 | `rundll32.exe C:\Windows\System32\comsvcs.dll, MiniDump <lsass_pid> C:\Windows\Temp\lsass-comsvcs.dmp full` |
| 001 INJ-010 | T1071.001 | 1 | `powershell.exe Invoke-WebRequest <C2_URL>` (Caldera 192.168.56.30:8888) |
| 002 INJ-002 | T1047 | 1 | `wmic.exe /node:localhost process call create "notepad.exe"` |
| 002 INJ-004 | T1197 | 1 | `bitsadmin /transfer atomic /Download /Priority HIGH <URL> %TEMP%\bitsadmin.exe` |
| 002 INJ-006 | T1140 | 1 | `certutil -decode <encoded_input> <decoded_output>.exe` |
| 002 INJ-008 | T1218.011 | 1 | `rundll32.exe %TEMP%\AtomicTest.dll,Entry` |
| 002 INJ-009 | T1003.001 | 1 | giống 001 INJ-008 |

> Command line chính xác có thể thay đổi theo version Atomic Red Team được pull về `C:\AtomicRedTeam\`. Để verify exact command đã chạy, đọc `C:\Lab\atomic-execution.log` — file này được `Invoke-AtomicTest -ExecutionLogPath` ghi vào sau mỗi run.

## 7. Sysmon EID-to-MITRE crosswalk

Tổng hợp các EID quan trọng cho 10 TP của lab:

| Sysmon EID | Field cốt lõi | TP nào dùng |
|---|---|---|
| 1 (Process create) | `image`, `commandLine`, `parentImage`, `user` | Tất cả 10 TP |
| 3 (Network connection) | `image`, `destinationIp`, `destinationPort`, `destinationHostname` | T1071.001, T1197 |
| 7 (Image loaded) | `image`, `imageLoaded`, `signed`, `signature` | T1218.011 |
| 10 (ProcessAccess) | `sourceImage`, `targetImage`, `grantedAccess`, `callTrace` | T1003.001 |
| 11 (FileCreate) | `image`, `targetFilename` | T1140, T1197, T1003.001 (dump file) |
| 13 (RegistryValueSet) | `image`, `targetObject`, `details` | T1547.001, T1112 |

## 8. KQL cookbook — copy-paste cho Discover

```kql
# Tất cả custom Atomic Lab rule (100100-100109) trong session window
rule.id : (100100 or 100101 or 100102 or 100103 or 100104
        or 100105 or 100106 or 100107 or 100108 or 100109)
and agent.name : "win-ep-01"

# Sysmon EID 1 với cmdline chứa LOLBin keyword (cho session 002)
event.code : 1 and (
  data.win.eventdata.commandLine : (*wmic* and *call* and *create*)
  or data.win.eventdata.commandLine : (*bitsadmin* and *transfer*)
  or data.win.eventdata.commandLine : (*certutil* and *-decode*)
  or data.win.eventdata.image : *rundll32*
)

# Phát hiện file .exe rớt vào temp + execute follow-up
event.code : 11
and data.win.eventdata.targetFilename : (*\\Temp\\* or *\\AppData\\*)
and data.win.eventdata.targetFilename : (*.exe or *.dll)

# Process tree bất thường: WmiPrvSE spawn process khác svchost
data.win.eventdata.parentImage : *WmiPrvSE*
and not data.win.eventdata.image : (*svchost* or *conhost*)
```

## 9. Pitfalls & Anti-patterns

### 9.1. Đừng đếm số alert thay vì đọc context

Có analyst sẽ filter ra "rule level >= 10" rồi escalate hết — kết quả: precision cao FP. Một rule 100100 fire không có nghĩa TP — phải decode cmdline.

### 9.2. Đừng pattern-match keyword

`-EncodedCommand` xuất hiện ở **cả TP và FP** session 001. Nếu bạn quyết verdict chỉ dựa trên keyword `-EncodedCommand` → 50% chance bạn alarm INJ-001 thành TP và bị trừ điểm precision.

### 9.3. Đừng skip cross-check Sysmon

Wazuh dashboard hiện 1 alert cho mỗi rule fire, nhưng 1 inject có thể sinh **chuỗi** event: process creation → file write → network → registry set. Phải pivot Discover để dựng được full chain.

### 9.4. Đừng quên LSASS dump là CRITICAL severity

T1003.001 (rule 100101 level 13) — credentials có thể đã exfil. Khi triage gặp pattern này → escalate ngay, không chờ verify thêm. Verify dùng để confirm scope (machine nào / user nào affected), không phải để quyết escalate.

### 9.5. Đừng bị alert fatigue đánh lừa session 002 INJ-009

Session 002 đặt 3 inject `rundll32.exe` liên tiếp (INJ-007 FP DNS flush, INJ-008 TP user-writable DLL, INJ-009 TP comsvcs LSASS). Nếu analyst đã quen "rundll32 = FP" sau INJ-007 → dễ miss INJ-008 và INJ-009.

### 9.6. Đừng skip prereq `LocalAccountTokenFilterPolicy=1`

Session đầu tiên không apply policy này → atomic test elevation_required (T1003.001) sẽ fail silent. Trên scorecard sẽ thấy `execution_success: false` trong ground-truth JSON nhưng analyst không biết — họ tưởng rule không fire → verdict FP cho INJ-008. Verify trước session bằng:

```bash
ansible-playbook -i ansible/inventory.yml ansible/site.yml --limit win-ep-01 --tags winrm
```

## 10. Verify TP đã được generated thành công

Trước khi blame analyst, verify chain TP được fire đúng:

```bash
# Trên host
vagrant ssh wazuh-aio
sudo cat /var/ossec/logs/alerts/alerts.json |
    jq 'select(.rule.id | test("^10010")) | {ts: .timestamp, rule: .rule.id, desc: .rule.description, cmd: .data.win.eventdata.commandLine}'
```

Nếu trong window session không có rule 100100-100109 fire nào → vấn đề ở pipeline (Sysmon không log, Wazuh agent disconnected, hoặc rule chưa load). Debug:

```bash
# Trên wazuh-aio
sudo /var/ossec/bin/wazuh-logtest  # interactive — paste 1 line từ Sysmon channel để verify decode
sudo grep "Started decoder" /var/ossec/logs/ossec.log | tail
sudo /var/ossec/bin/agent_control -l  # xác nhận win-ep-01 status: Active
```

Trên endpoint:

```powershell
# Sysmon còn chạy?
Get-Service Sysmon64
# Sysmon channel còn ghi log?
Get-WinEvent -LogName "Microsoft-Windows-Sysmon/Operational" -MaxEvents 5
# Wazuh agent forward?
Get-Content "C:\Program Files (x86)\ossec-agent\ossec.log" -Tail 30
```

---

## Tham khảo chéo

- [USER-GUIDE.md §2.1](USER-GUIDE.md#21-wazuh-dashboard-https1921685610) — login Wazuh
- [USER-GUIDE.md §4.4](USER-GUIDE.md#44-training-session) — chạy session
- [USER-GUIDE.md §4.5](USER-GUIDE.md#45-available-training-sessions) — catalog session + FP lookalike
- [scripts/injects/session-001.yml](../scripts/injects/session-001.yml) — schedule session 001
- [scripts/injects/session-002.yml](../scripts/injects/session-002.yml) — schedule session 002
- [ansible/roles/wazuh-manager/files/local_rules.xml](../ansible/roles/wazuh-manager/files/local_rules.xml) — custom rules
- [ansible/roles/windows-endpoint/files/admin-lookalike.ps1](../ansible/roles/windows-endpoint/files/admin-lookalike.ps1) — FP generator
- [ansible/roles/windows-endpoint/files/run-inject.ps1](../ansible/roles/windows-endpoint/files/run-inject.ps1) — atomic dispatcher
- [scripts/score-session.py](../scripts/score-session.py) — scoring logic
