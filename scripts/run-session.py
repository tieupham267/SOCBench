#!/usr/bin/env python3
"""
Wazuh SOC Lab — Session Orchestrator

Đọc inject schedule YAML và execute từng inject đúng thời điểm.
Tự động generate ground truth JSON với timestamps thực tế.
Sau session, export alerts từ Wazuh manager qua SSH.

Usage:
    python3 run-session.py \\
        --schedule scripts/injects/session-001.yml \\
        --session-id 001 \\
        --ground-truth-out ground-truth/session-001-truth.json \\
        --alerts-out reports/session-001-alerts.json
"""

import argparse
import json
import logging
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

import yaml
import winrm
import requests
import urllib3

urllib3.disable_warnings(urllib3.exceptions.InsecureRequestWarning)

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%H:%M:%S"
)
log = logging.getLogger("orchestrator")

# ─── Defaults ────────────────────────────────────────────────
DEFAULTS = {
    "wazuh_manager_ip": "192.168.56.10",
    "win_endpoint_ip": "192.168.56.20",
    "lin_endpoint_ip": "192.168.56.21",
    "caldera_ip": "192.168.56.30",
    "caldera_port": 8888,
    "caldera_api_key": "ADMIN123",  # default insecure mode
    "winrm_user": "vagrant",
    "winrm_password": "vagrant",
    "wazuh_ssh_user": "vagrant",
    # Vagrant private key copied to kali by Vagrantfile provisioner
    # (roles/kali-attacker provisioner #3). Override qua --config nếu chạy
    # script ngoài kali-attacker hoặc dùng key khác.
    "wazuh_ssh_key": "/home/vagrant/.ssh/socbench/wazuh-aio.key",
}


# ─── Inject executors ────────────────────────────────────────

class WindowsExecutor:
    """Thực thi inject trên Windows endpoint qua WinRM."""

    def __init__(self, host, user, password):
        self.session = winrm.Session(
            f"http://{host}:5985/wsman",
            auth=(user, password),
            transport="basic"
        )

    def run_inject(self, method, identifier, test_number=1):
        """
        method:     'atomic' | 'admin-lookalike' | 'custom'
        identifier: atomic test ID, lookalike type, hoặc raw command
        """
        ps = f"& C:\\Lab\\run-inject.ps1 -Method {method} -Identifier '{identifier}' -TestNumber {test_number}"
        result = self.session.run_ps(ps)
        if result.status_code != 0:
            log.error(f"WinRM execution error: {result.std_err.decode(errors='ignore')}")
            return None
        try:
            return json.loads(result.std_out.decode().strip().split("\n")[-1])
        except json.JSONDecodeError:
            log.warning(f"Could not parse JSON output: {result.std_out!r}")
            return None


class CalderaExecutor:
    """Trigger Caldera operation qua REST API v2."""

    def __init__(self, host, port, api_key):
        self.base = f"http://{host}:{port}/api/v2"
        self.headers = {"KEY": api_key, "Content-Type": "application/json"}

    def start_operation(self, adversary_id, agent_group="red"):
        """Khởi động operation với adversary có sẵn."""
        ts_start = datetime.now(timezone.utc).isoformat()
        payload = {
            "name": f"lab-op-{int(time.time())}",
            "adversary": {"adversary_id": adversary_id},
            "planner": {"id": "atomic"},
            "source": {"id": "basic"},
            "group": agent_group,
            "auto_close": True,
            "state": "running"
        }
        try:
            r = requests.post(
                f"{self.base}/operations",
                headers=self.headers,
                json=payload,
                timeout=30
            )
            r.raise_for_status()
            return {
                "timestamp_start": ts_start,
                "timestamp_end": datetime.now(timezone.utc).isoformat(),
                "success": True,
                "operation_id": r.json().get("id")
            }
        except Exception as e:
            log.error(f"Caldera operation error: {e}")
            return {"success": False, "error": str(e)}


class LocalExecutor:
    """Chạy lệnh local trên control node (vd. nmap scan)."""

    @staticmethod
    def run_command(cmd):
        ts_start = datetime.now(timezone.utc).isoformat()
        try:
            subprocess.run(cmd, shell=True, check=True, timeout=120,
                          capture_output=True)
            return {
                "timestamp_start": ts_start,
                "timestamp_end": datetime.now(timezone.utc).isoformat(),
                "success": True
            }
        except Exception as e:
            return {"success": False, "error": str(e)}


# ─── Wazuh alert exporter ────────────────────────────────────

def export_wazuh_alerts(manager_ip, time_start, time_end, output_path,
                        ssh_user="vagrant", ssh_key=None):
    """
    SSH vào Wazuh manager, dùng jq filter alerts.json theo time window.
    """
    log.info(f"Exporting alerts từ {time_start} đến {time_end}...")

    jq_filter = (
        f'select(.timestamp >= "{time_start}" and .timestamp <= "{time_end}")'
    )

    key_arg = f"-i {ssh_key}" if ssh_key else ""
    # BatchMode=yes: fail ngay nếu auth không pass thay vì hỏi password (gây
    # hang đến timeout). ConnectTimeout=10: fail nhanh nếu network/host down.
    cmd = (
        f'ssh -o BatchMode=yes -o StrictHostKeyChecking=no '
        f'-o ConnectTimeout=10 {key_arg} '
        f'{ssh_user}@{manager_ip} '
        f'"sudo cat /var/ossec/logs/alerts/alerts.json | jq -c \'{jq_filter}\'"'
    )

    try:
        result = subprocess.run(cmd, shell=True, check=True, timeout=120,
                              capture_output=True, text=True)
        with open(output_path, "w") as f:
            f.write(result.stdout)
        n_alerts = len(result.stdout.strip().split("\n")) if result.stdout.strip() else 0
        log.info(f"Exported {n_alerts} alerts → {output_path}")
        return n_alerts
    except subprocess.CalledProcessError as e:
        log.error(f"Wazuh export failed: {e.stderr}")
        return 0


# ─── Main session loop ───────────────────────────────────────

def run_session(schedule_path, session_id, ground_truth_out, alerts_out, config):
    """Đọc schedule, execute từng inject, generate ground truth."""

    with open(schedule_path) as f:
        schedule = yaml.safe_load(f)

    injects = schedule.get("injects", [])
    log.info(f"Loaded {len(injects)} injects from {schedule_path}")

    # Init executors
    win_exec = WindowsExecutor(
        config["win_endpoint_ip"],
        config["winrm_user"],
        config["winrm_password"]
    )
    caldera_exec = CalderaExecutor(
        config["caldera_ip"],
        config["caldera_port"],
        config["caldera_api_key"]
    )

    # Session bookmarks
    scale = config.get("time_scale", 1.0)
    session_start = datetime.now(timezone.utc)
    log.info(f"=== Session {session_id} started at {session_start.isoformat()} ===")
    if scale != 1.0:
        max_orig = max((i.get("delay_min", 0) for i in injects), default=0)
        log.info(f"Time scale: {scale}x → max delay {max_orig} min → {max_orig * scale:.1f} min (+60s buffer)")

    ground_truth = {
        "session_id": session_id,
        "schedule_file": str(schedule_path),
        "time_scale": scale,
        "timestamp_start": session_start.isoformat(),
        "events": []
    }

    # Sort injects by delay_min
    injects = sorted(injects, key=lambda x: x.get("delay_min", 0))

    for inject in injects:
        scaled_delay = inject["delay_min"] * scale
        target_time = session_start.timestamp() + (scaled_delay * 60)
        wait_sec = target_time - time.time()
        if wait_sec > 0:
            log.info(f"Sleeping {wait_sec:.0f}s until T+{scaled_delay:.2f}min (orig T+{inject['delay_min']}min) for {inject['id']}")
            time.sleep(wait_sec)

        log.info(f">>> Executing {inject['id']} ({inject['type']}) — {inject.get('description','')}")

        # Dispatch theo method
        method = inject.get("method", "atomic")
        result = None

        if method == "atomic":
            result = win_exec.run_inject(
                "atomic",
                inject["technique"],
                inject.get("test_number", 1)
            )
        elif method == "admin-lookalike":
            result = win_exec.run_inject("admin-lookalike", inject["lookalike_type"])
        elif method == "caldera":
            result = caldera_exec.start_operation(inject["adversary_id"])
        elif method == "local":
            result = LocalExecutor.run_command(inject["command"])
        else:
            log.warning(f"Unknown method '{method}' for {inject['id']}, skipping")
            continue

        if result and result.get("success"):
            log.info(f"    ✓ {inject['id']} executed successfully")
        else:
            err = (result or {}).get("error", "unknown")
            log.warning(f"    ✗ {inject['id']} failed: {err}")

        # Append vào ground truth
        gt_entry = {
            "id": inject["id"],
            "label": inject["type"],  # TP / FP / NOISE
            "host": inject.get("host", "win-ep-01"),
            "method": method,
            "technique": inject.get("technique"),
            "description": inject.get("description"),
            "expected_iocs": inject.get("expected_iocs", []),
            "expected_alerts": inject.get("expected_alerts", []),
            "lookalike_pair": inject.get("lookalike_pair"),
            "difficulty": inject.get("difficulty", "medium"),
            "rationale": inject.get("rationale"),
            "timestamp_start": (result or {}).get("timestamp_start"),
            "timestamp_end": (result or {}).get("timestamp_end"),
            "execution_success": (result or {}).get("success", False)
        }
        ground_truth["events"].append(gt_entry)

    # Buffer 60s để Wazuh xử lý alerts cuối
    log.info("Waiting 60s for final alerts to be processed...")
    time.sleep(60)

    session_end = datetime.now(timezone.utc)
    ground_truth["timestamp_end"] = session_end.isoformat()

    # Write ground truth
    Path(ground_truth_out).parent.mkdir(parents=True, exist_ok=True)
    with open(ground_truth_out, "w") as f:
        json.dump(ground_truth, f, indent=2)
    log.info(f"Ground truth → {ground_truth_out}")

    # Export Wazuh alerts
    Path(alerts_out).parent.mkdir(parents=True, exist_ok=True)
    n_alerts = export_wazuh_alerts(
        config["wazuh_manager_ip"],
        session_start.isoformat(),
        session_end.isoformat(),
        alerts_out,
        ssh_user=config["wazuh_ssh_user"],
        ssh_key=config["wazuh_ssh_key"],
    )

    # Summary
    tp = sum(1 for e in ground_truth["events"] if e["label"] == "TP")
    fp = sum(1 for e in ground_truth["events"] if e["label"] == "FP")
    noise = sum(1 for e in ground_truth["events"] if e["label"] == "NOISE")
    success = sum(1 for e in ground_truth["events"] if e["execution_success"])

    log.info("=" * 60)
    log.info(f"Session {session_id} complete")
    log.info(f"  Duration:        {(session_end - session_start).total_seconds()/60:.1f} min")
    log.info(f"  Injects:         {len(ground_truth['events'])} total ({success} ok)")
    log.info(f"  Breakdown:       TP={tp}  FP={fp}  NOISE={noise}")
    log.info(f"  Wazuh alerts:    {n_alerts}")
    log.info("=" * 60)


def main():
    parser = argparse.ArgumentParser(description="Wazuh SOC Lab Session Orchestrator")
    parser.add_argument("--schedule", required=True, help="Path to YAML schedule")
    parser.add_argument("--session-id", required=True)
    parser.add_argument("--ground-truth-out", required=True)
    parser.add_argument("--alerts-out", required=True)
    parser.add_argument("--config", help="Optional config JSON override")
    parser.add_argument("--scale", type=float, default=1.0,
                        help="Scale tất cả delay_min theo factor (default 1.0). "
                             "Vd: 0.25 nén 60min schedule → 15min cho QA smoke "
                             "test. Buffer 60s cuối session KHÔNG scale.")
    args = parser.parse_args()

    if args.scale <= 0:
        parser.error("--scale phải > 0")

    config = DEFAULTS.copy()
    if args.config and Path(args.config).exists():
        with open(args.config) as f:
            config.update(json.load(f))
    config["time_scale"] = args.scale

    try:
        run_session(args.schedule, args.session_id,
                   args.ground_truth_out, args.alerts_out, config)
    except KeyboardInterrupt:
        log.warning("Interrupted by user. Partial ground truth may be saved.")
        sys.exit(130)
    except Exception as e:
        log.exception(f"Session failed: {e}")
        sys.exit(1)


if __name__ == "__main__":
    main()
