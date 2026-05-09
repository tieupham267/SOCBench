# Contributing to SOCBench

Thank you for considering a contribution. SOCBench is built and used by SOC teams in the field, and improvements from real-world use are the most valuable.

## Ways to contribute

### 1. New inject scenarios

The most useful contributions are **new realistic scenarios**, especially:

- Industry-specific (healthcare, OT/ICS, government)
- Cloud-native (AWS, Azure, GCP attacks)
- Identity-focused (OAuth abuse, SSO bypass, MFA fatigue)
- Insider threat patterns

Each new inject should include:

- A **TP** with clear MITRE ATT&CK mapping and Atomic test ID (or Caldera ability)
- An **FP look-alike pair** that triggers similar telemetry but is benign
- A `rationale` field explaining the analyst decision tree
- Expected IOCs and Wazuh alert IDs

Submit as a new YAML in `scripts/injects/` named `session-<descriptive-name>.yml`.

### 2. Wazuh detection rules

Add to `ansible/roles/wazuh-manager/files/local_rules.xml`. Each rule must:

- Map to a MITRE technique with `<mitre>` tags
- Include a comment with the test it's designed to detect
- Avoid false positives on common admin activity (test against the noise simulator)

### 3. Bug fixes and improvements

- Use clear commit messages: `fix(orchestrator): handle Caldera timeout`
- Reference issues with `Closes #N` or `Refs #N`
- Update tests/docs if behavior changes

### 4. Documentation

- Translation of inject descriptions (currently mixed Vietnamese/English)
- Setup guides for additional hypervisors (Proxmox, ESXi, Hyper-V)
- Compliance mappings for jurisdictions beyond Vietnam

## Pull request process

1. Fork and create a feature branch (`feature/your-thing`)
2. Make changes with clear commits
3. Test locally:
   ```bash
   bash verify-structure.sh
   python3 -c "import yaml; [yaml.safe_load(open(f)) for f in ['scripts/injects/session-001.yml']]"
   python3 -m py_compile scripts/*.py
   ```
4. Submit PR with description of:
   - What changed
   - Why it changed
   - How you tested it
5. PRs are reviewed for: code quality, scenario realism, no offensive-only additions

## Code style

- **Python:** PEP 8, type hints encouraged, no external deps beyond `requirements.txt`
- **Ansible:** roles structured per Ansible best practices, idempotent tasks
- **YAML inject schedules:** 2-space indent, comments on every TP/FP pair explaining rationale
- **PowerShell scripts:** verb-Noun naming, error handling with `-EA SilentlyContinue` only when intentional

## What we will not merge

- Functional malware or evasion techniques targeting production EDR
- Inject scenarios without `rationale` fields
- Scripts that hard-code internet-facing IPs or domains
- Changes that break the `make deploy` → `make session` → `make score` workflow

## Recognition

Contributors are listed in `CONTRIBUTORS.md`. For substantial contributions (new scenario sets, major features), we'll add you to the project maintainers list.

Questions? Open a Discussion on GitHub before starting large changes.
