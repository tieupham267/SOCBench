# SOCBench

> Automated SOC Tier 1 training lab with Wazuh, Atomic Red Team, and Caldera. Generates labeled datasets with True Positive and False Positive look-alike pairs for analyst skill assessment.

[![Vagrant](https://img.shields.io/badge/Vagrant-2.4+-blue?logo=vagrant)](https://www.vagrantup.com/)
[![Ansible](https://img.shields.io/badge/Ansible-2.15+-red?logo=ansible)](https://www.ansible.com/)
[![Wazuh](https://img.shields.io/badge/Wazuh-4.x-green)](https://wazuh.com/)
[![MITRE ATT&CK](https://img.shields.io/badge/MITRE%20ATT%26CK-mapped-orange)](https://attack.mitre.org/)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A SOC Tier 1 workbench for fintech and financial services teams. End-to-end automation: spin up a 4-VM lab, run inject schedules with mixed True/False Positives, auto-generate ground truth, and score analyst answers against confusion matrix metrics.

## Why SOCBench

Most SOC training datasets are **either** raw logs without context (BOTS, EVTX-ATTACK-SAMPLES) **or** vendor CTFs you can't customize. SOCBench sits in between: you control the inject schedule, the ratio of True/False Positives, the look-alike pairs that teach analysts to think — and you get scoring metrics out of the box.

Built for organizations that need **repeatable, measurable** Tier 1 training tied to compliance frameworks (ISO 27001, PCI DSS, NHNN circulars).

## Features

- **End-to-end automation** — `make deploy` provisions 4 VMs, configures Wazuh + Sysmon + auditd + Atomic Red Team + Caldera
- **Inject orchestrator** — declarative YAML schedule, dispatches via WinRM/SSH/Caldera REST API at exact timestamps
- **Auto ground truth** — JSON generated from actual execution timestamps, not hardcoded
- **TP/FP look-alike pairs** — every TP has a benign counterpart that triggers similar telemetry, forcing analysts to reason about context
- **Auto-scorer** — confusion matrix, Recall / Precision / F1 / MTTT, color-coded HTML scorecard per analyst
- **Schedule generator** — generate new sessions with custom TP/FP ratios for different difficulty levels
- **VirtualBox or VMware** — drop-in Vagrantfile patch for VMware Workstation users
- **Compliance-mapped** — ISO 27001:2022, PCI DSS v4.0, NHNN TT 09/2020, NIST CSF 2.0

## Deployment options

SOCBench supports **two deployment paths** with shared Ansible/Python core:

| Path | Tool | Best for | Setup time | Doc |
| --- | --- | --- | --- | --- |
| **Local single-user** | Vagrant + VirtualBox/VMware | Cá nhân học, demo PoC | ~30 min | [docs/INSTALL.md](docs/INSTALL.md) |
| **Team / cohort** | Terraform + Packer + XCP-ng | Cohort training, multi-analyst assessment | ~2-3h (one-time) | [docs/INSTALL-XCPNG.md](docs/INSTALL-XCPNG.md) |

Cả 2 path **share** Ansible roles, Python orchestrator, scoring scripts → maintain 1 lần, dùng 2 nơi.

> **Lab đã chạy xong, cần URL / credentials / cách SSH-RDP?** → [docs/USER-GUIDE.md](docs/USER-GUIDE.md).
>
> **Gặp lỗi khi cài / chạy lab?** Xem trước [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) — gom các sự cố hay gặp (WinRM Public profile, Wazuh agent không enroll, Caldera UI 8888, …) kèm root-cause và fix.

## Quickstart (local path)

```bash
git clone https://github.com/<your-org>/socbench
cd socbench

# 1. Provision lab (~30 min first time)
make deploy

# 2. Run a 60-minute training session (auto-generates ground truth)
make session SESSION_ID=001

# 3. Score analyst answers
make score SESSION_ID=001 ANSWERS=analyst-answers/trainee-a.csv
```

That's it. Open the HTML scorecard at `reports/session-001-trainee-a-scorecard.html`.

## Quickstart (team path)

```bash
# One-time: build templates trên XCP-ng pool
make packer-build-all

# Per analyst: provision 1 lab riêng
make tf-init
make tf-deploy LAB_ID=alice

# Configure + run sessions giống local path (qua Kali của lab đó)
# Xem docs/INSTALL-XCPNG.md cho flow đầy đủ
```

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    LAB NETWORK 192.168.56.0/24              │
│                                                             │
│  ┌──────────────┐    ┌──────────────┐    ┌──────────────┐   │
│  │  Wazuh AIO   │    │  WIN-EP-01   │    │  LIN-EP-01   │   │
│  │  Mgr+Idx+Dsh │◄───┤  Sysmon+ART  │    │  auditd      │   │
│  │  .56.10      │    │  .56.20      │    │  .56.21      │   │
│  └──────────────┘    └──────┬───────┘    └──────┬───────┘   │
│         ▲                   │                   │           │
│         │                   ▼                   ▼           │
│         │            ┌──────────────────────────────┐       │
│         └────────────┤  KALI .56.30                 │       │
│                      │  Caldera + Ansible control   │       │
│                      └──────────────────────────────┘       │
└─────────────────────────────────────────────────────────────┘
```

## Host requirements

- **OS:** Windows 10/11, macOS, or Linux
- **Hardware:** 16 GB RAM minimum (32 GB recommended), 250 GB free SSD, virtualization enabled in BIOS
- **Hypervisor:** VirtualBox 7.x (default) or VMware Workstation Pro 17.6.2+ (free since Nov 2024)
- **Tooling:** Vagrant 2.4+, Python 3.10+
- **Ansible control node:** WSL2/Linux VM/Kali (Ansible doesn't run natively on Windows)

For VMware users, swap the Vagrantfile:

```bash
mv Vagrantfile Vagrantfile.virtualbox
mv Vagrantfile.vmware Vagrantfile
vagrant plugin install vagrant-vmware-desktop
```

For Kali as Ansible control node, run inside Kali after `vagrant up`:

```bash
bash /vagrant/bootstrap-kali-control.sh
```

## Project structure

```
socbench/
├── Vagrantfile              # 4 VM provisioning (VirtualBox)
├── Vagrantfile.vmware       # Drop-in patch for VMware Workstation
├── bootstrap-kali-control.sh # Auto-setup Kali as Ansible control node
├── Makefile                 # All workflows in one command
├── ansible/
│   ├── site.yml             # Master playbook
│   └── roles/               # wazuh-manager, windows-endpoint, linux-endpoint, kali-attacker
├── scripts/
│   ├── run-session.py       # Inject orchestrator
│   ├── score-session.py     # Confusion matrix + HTML scorecard
│   ├── generate-schedule.py # New session generator
│   └── injects/
│       └── session-001.yml  # 60-min session with 6 TP + 5 FP + 2 NOISE
├── ground-truth/            # Auto-generated per session (gitignored)
└── reports/                 # HTML scorecards (gitignored)
```

## How injects work

Each inject in the YAML schedule has a `type` (`TP`/`FP`/`NOISE`), a `method` (`atomic`/`admin-lookalike`/`caldera`/`local`), and optionally a `lookalike_pair` linking it to its counterpart.

Example pair from `session-001.yml`:

```yaml
- id: INJ-001        # FP look-alike
  type: FP
  delay_min: 5
  method: admin-lookalike
  lookalike_type: encoded-ps
  description: "Admin runs PS -EncodedCommand for legitimate inventory script"
  lookalike_pair: INJ-002
  rationale: |
    Decoded payload is Get-Service inventory. Parent is explorer.exe.
    No outbound network. Decision: decode base64 → check payload.

- id: INJ-002        # TP — same surface, different intent
  type: TP
  delay_min: 12
  method: atomic
  technique: T1059.001
  test_number: 1
  description: "PowerShell encoded malicious command (Atomic test)"
  lookalike_pair: INJ-001
  rationale: |
    Encoded payload contains FromBase64String + IEX → malicious indicator.
    Outbound TCP to non-standard port. Classic obfuscation pattern.
```

The pairing is what teaches analysts to **reason about context** rather than pattern-match alerts.

## Atomic test catalog

10 starter techniques included; more can be added:

| MITRE ID | Test | Surface |
|----------|------|---------|
| T1059.001 | PowerShell encoded command | Execution |
| T1003.001 | LSASS dump (comsvcs.dll) | Credential Access |
| T1053.005 | Scheduled task creation | Persistence |
| T1547.001 | Registry Run key | Persistence |
| T1071.001 | HTTP C2 simulation | C&C |
| T1218.011 | Rundll32 abuse | Defense Evasion |
| T1136.001 | Local user creation | Persistence |
| T1112 | Modify Registry | Defense Evasion |
| T1082 | System info discovery | Discovery |
| T1105 | Ingress tool transfer | C&C |

## Scoring metrics

Each session produces an HTML scorecard with:

- **Confusion matrix** — TP, FN (critical), FP (wasted), TN
- **Recall** — target ≥95% (don't miss attacks)
- **Precision** — target ≥70% (don't flood Tier 2)
- **F1 score**
- **MTTT** (Mean Time To Triage)
- **Per-inject breakdown** with analyst notes vs. ground truth rationale

The scorecard is designed to drive **debrief sessions**, not just produce a number. Look at FN root causes, look-alike pair decisions, and TTT outliers.

## Compliance mapping

| Framework | Control |
|-----------|---------|
| ISO 27001:2022 | A.5.24 (incident planning), A.8.16 (monitoring) |
| PCI DSS v4.0 | Req 10 (logging), Req 12.10.4 (IR training) |
| NHNN TT 09/2020 | Điều 47 (đào tạo nhân sự ATTT) |
| NIST CSF 2.0 | DE.AE-3, RS.AN-1, RS.MI-1 |

## Roadmap

- [ ] Fintech-specific scenarios (OAuth abuse, API credential stuffing, account takeover)
- [ ] Sigma rule auto-conversion to Wazuh format
- [ ] Multi-analyst leaderboard for cohort training
- [ ] Jupyter notebook for self-service analyst practice
- [ ] Cloud-native variant (AWS/Azure for distributed teams)
- [ ] Pre-built Caldera adversary profiles for advanced sessions

## Contributing

PRs welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). Areas where help is most useful:

- New inject scenarios (especially industry-specific)
- Wazuh rules for additional MITRE techniques
- VMware Fusion (macOS) compatibility testing
- Translation of inject descriptions

## Security

This is a **lab environment**. Default credentials, disabled Defender on endpoints, and insecure Caldera mode are intentional for training but **must never** be exposed to production networks. See [SECURITY.md](SECURITY.md).

## License

MIT — see [LICENSE](LICENSE).

## Acknowledgments

Built on top of:
- [Wazuh](https://wazuh.com/) — open source SIEM/XDR
- [Atomic Red Team](https://github.com/redcanaryco/atomic-red-team) by Red Canary
- [MITRE Caldera](https://github.com/mitre/caldera) — adversary emulation
- [sysmon-modular](https://github.com/olafhartong/sysmon-modular) by Olaf Hartong
- [Florian Roth's auditd rules](https://github.com/Neo23x0/auditd)

---

**Naming:** SOC + Bench — a workbench for SOC analysts. Also a play on benchmark, since the project is fundamentally about measuring analyst performance under realistic conditions.
