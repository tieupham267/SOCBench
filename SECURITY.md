# Security Policy

## ⚠️ This is a lab environment

SOCBench provisions an **intentionally vulnerable training environment**. Default behaviors include:

- **Default credentials** (`vagrant/vagrant`) on all VMs
- **Disabled Windows Defender real-time monitoring** on the Windows endpoint (so Atomic Red Team payloads execute predictably)
- **Caldera in `--insecure` mode** with default API key
- **WinRM with HTTP Basic auth** (no certificate validation)
- **Sysmon and auditd configurations** that intentionally expose internals for analyst training

These defaults are required for training and **must never be applied to production systems**.

## Required isolation

Run SOCBench in a network that is:

1. **Isolated** from production, corporate, and customer networks
2. **Air-gapped or NAT-only** — the lab subnet `192.168.56.0/24` should not be routable to the Internet except for initial package downloads
3. **Documented** in your asset inventory as a non-production training environment
4. **Time-limited** — destroy lab VMs after sessions if running on shared hardware

## Reporting a vulnerability

If you discover a security issue in the SOCBench code itself (orchestrator, scorer, Ansible roles, etc.) — **not** in the deliberately weakened lab targets — please:

1. **Do not open a public GitHub issue**
2. Email the maintainers (see `MAINTAINERS.md` or repo contact)
3. Allow 30 days for triage and fix before public disclosure

We treat SOCBench code seriously even though the targets are intentionally weak. A bug in the orchestrator that, for example, executes attacker-controlled YAML as code on the host would be a real vulnerability.

## What is NOT a vulnerability

- Default Vagrant credentials on lab VMs (intentional)
- Atomic Red Team or Caldera being detectable as malware by host AV (expected)
- Wazuh agent running with high privileges (required)
- Ground truth files containing details of attack techniques (this is the dataset)

## Scope of the project

SOCBench is **defensive security tooling**. It uses offensive tools (Atomic Red Team, Caldera) for the legitimate purpose of training defenders. We do not accept contributions that:

- Add evasion techniques designed to bypass production EDR/AV products
- Include functional malware payloads beyond what Atomic Red Team or Caldera already provide
- Target real-world systems outside the lab network

## Compliance considerations

If you use SOCBench in a regulated environment (PCI DSS, ISO 27001, NHNN circulars, NIST 800-53), document the lab as a **separate scope** from production with clear boundaries:

- Network segmentation evidence
- Asset register entry as "training/sandbox"
- Change management records for lab snapshots
- Personnel who have access to the lab
