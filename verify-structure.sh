#!/bin/bash
# Quick sanity check cho project structure

set -e

echo "=== Project structure check ==="
required_files=(
    "Vagrantfile"
    "Makefile"
    "README.md"
    "ansible/site.yml"
    "ansible/inventory.yml"
    "ansible/roles/wazuh-manager/tasks/main.yml"
    "ansible/roles/wazuh-manager/files/local_rules.xml"
    "ansible/roles/windows-endpoint/tasks/main.yml"
    "ansible/roles/windows-endpoint/templates/ossec.conf.j2"
    "ansible/roles/windows-endpoint/files/user-simulator.ps1"
    "ansible/roles/windows-endpoint/files/admin-lookalike.ps1"
    "ansible/roles/windows-endpoint/files/run-inject.ps1"
    "ansible/roles/linux-endpoint/tasks/main.yml"
    "ansible/roles/kali-attacker/tasks/main.yml"
    "scripts/run-session.py"
    "scripts/score-session.py"
    "scripts/generate-schedule.py"
    "scripts/requirements.txt"
    "scripts/injects/session-001.yml"
    "scripts/sample-analyst-answers.csv"
)

missing=0
for f in "${required_files[@]}"; do
    if [ -f "$f" ]; then
        echo "  ✓ $f"
    else
        echo "  ✗ MISSING: $f"
        missing=$((missing + 1))
    fi
done

if [ $missing -eq 0 ]; then
    echo ""
    echo "✓ All $((${#required_files[@]})) required files present"
else
    echo ""
    echo "✗ $missing file(s) missing"
    exit 1
fi
