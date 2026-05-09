#!/usr/bin/env python3
"""
Schedule generator — tạo inject schedule YAML mới với ratio TP/FP tùy chỉnh.

Usage:
    python3 generate-schedule.py \\
        --duration 90 \\
        --ratio 30:70 \\
        --techniques T1059.001,T1003.001,T1053.005,T1547.001 \\
        --output scripts/injects/session-100.yml
"""

import argparse
import random
from pathlib import Path

# Pool kỹ thuật + atomic test có sẵn cho mỗi
TECHNIQUE_CATALOG = {
    "T1059.001": {"name": "PowerShell encoded", "lookalike": "encoded-ps"},
    "T1003.001": {"name": "LSASS dump", "lookalike": None},
    "T1053.005": {"name": "Scheduled task", "lookalike": "sched-task"},
    "T1547.001": {"name": "Run key persistence", "lookalike": "run-key"},
    "T1071.001": {"name": "HTTP C2", "lookalike": None},
    "T1218.011": {"name": "Rundll32 abuse", "lookalike": "rundll32-control-panel"},
    "T1136.001": {"name": "Local user create", "lookalike": "user-create"},
    "T1112":     {"name": "Modify registry", "lookalike": "reg-modify"},
    "T1082":     {"name": "System discovery", "lookalike": None},
    "T1105":     {"name": "Tool transfer", "lookalike": None},
    "T1047":     {"name": "WMI execution", "lookalike": "wmi-query"},
    "T1197":     {"name": "BITS jobs abuse", "lookalike": "bitsadmin-download"},
    "T1140":     {"name": "Deobfuscate via certutil", "lookalike": "certutil-decode"},
}


def generate(duration_min, tp_ratio, techniques, output_path):
    n_total = duration_min // 5  # 1 inject mỗi ~5 phút
    n_tp = int(n_total * tp_ratio / 100)
    n_fp = n_total - n_tp

    # Filter techniques có lookalike (cho FP pair)
    paired = [t for t in techniques if TECHNIQUE_CATALOG[t]["lookalike"]]

    yaml_out = [
        f"# Auto-generated schedule",
        f"# Duration: {duration_min}min, Ratio TP/FP: {tp_ratio}:{100-tp_ratio}",
        f"",
        f'session_name: "Auto-generated {duration_min}min session"',
        f'duration_min: {duration_min}',
        f'',
        f'injects:',
    ]

    # Tạo TP/FP pairs trước
    inject_id = 1
    delay = 5
    for i in range(min(n_fp, len(paired))):
        tech = paired[i % len(paired)]
        info = TECHNIQUE_CATALOG[tech]

        # FP look-alike
        yaml_out.extend([
            f'',
            f'  - id: INJ-{inject_id:03d}',
            f'    type: FP',
            f'    delay_min: {delay}',
            f'    method: admin-lookalike',
            f'    lookalike_type: {info["lookalike"]}',
            f'    host: win-ep-01',
            f'    technique: {tech}-lookalike',
            f'    description: "Benign look-alike of {info["name"]}"',
            f'    lookalike_pair: INJ-{inject_id+1:03d}',
            f'    difficulty: medium',
        ])
        inject_id += 1
        delay += 4

        # TP pair tương ứng
        yaml_out.extend([
            f'',
            f'  - id: INJ-{inject_id:03d}',
            f'    type: TP',
            f'    delay_min: {delay}',
            f'    method: atomic',
            f'    technique: {tech}',
            f'    test_number: 1',
            f'    host: win-ep-01',
            f'    description: "{info["name"]} (Atomic)"',
            f'    lookalike_pair: INJ-{inject_id-1:03d}',
            f'    difficulty: medium',
        ])
        inject_id += 1
        delay += 4

    # Thêm TP còn lại không có pair
    remaining_tp = n_tp - min(n_fp, len(paired))
    techs_no_pair = [t for t in techniques if not TECHNIQUE_CATALOG[t]["lookalike"]]
    for i in range(remaining_tp):
        tech = techs_no_pair[i % len(techs_no_pair)] if techs_no_pair else techniques[0]
        info = TECHNIQUE_CATALOG[tech]
        yaml_out.extend([
            f'',
            f'  - id: INJ-{inject_id:03d}',
            f'    type: TP',
            f'    delay_min: {delay}',
            f'    method: atomic',
            f'    technique: {tech}',
            f'    test_number: 1',
            f'    host: win-ep-01',
            f'    description: "{info["name"]} (Atomic)"',
            f'    difficulty: medium',
        ])
        inject_id += 1
        delay += 4

    Path(output_path).parent.mkdir(parents=True, exist_ok=True)
    with open(output_path, "w") as f:
        f.write("\n".join(yaml_out) + "\n")

    print(f"✓ Generated {n_tp} TP + {n_fp} FP injects → {output_path}")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--duration", type=int, default=60)
    p.add_argument("--ratio", default="30:70", help="TP:FP ratio, vd. 30:70")
    p.add_argument("--techniques", default=",".join(TECHNIQUE_CATALOG.keys()))
    p.add_argument("--output", required=True)
    args = p.parse_args()

    tp_ratio = int(args.ratio.split(":")[0])
    techniques = [t.strip() for t in args.techniques.split(",") if t.strip() in TECHNIQUE_CATALOG]

    if not techniques:
        print("ERROR: No valid techniques in catalog")
        return 1

    generate(args.duration, tp_ratio, techniques, args.output)


if __name__ == "__main__":
    main()
