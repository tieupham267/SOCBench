#!/usr/bin/env python3
"""
Wazuh SOC Lab — Auto-Scorer

So sánh analyst answers (CSV) với ground truth (JSON), compute confusion matrix
và metric (Recall, Precision, F1, MTTT), output HTML scorecard.

CSV format:
    inject_id,verdict,timestamp_triaged,notes
    INJ-001,FP,2026-05-15T09:08:30+07:00,"Admin script - parent explorer"
    INJ-002,TP,2026-05-15T09:13:45+07:00,"Encoded PS với FromBase64String"

Verdict = TP | FP | SUSPICIOUS (suspicious được đếm như FN nếu thực tế là TP)
"""

import argparse
import csv
import html
import json
import sys
from datetime import datetime
from pathlib import Path


def parse_iso(ts):
    if not ts:
        return None
    try:
        return datetime.fromisoformat(ts.replace("Z", "+00:00"))
    except (ValueError, AttributeError):
        return None


def score(ground_truth_path, answers_path, output_path):
    with open(ground_truth_path) as f:
        gt = json.load(f)

    answers = {}
    with open(answers_path) as f:
        for row in csv.DictReader(f):
            answers[row["inject_id"]] = {
                "verdict": row["verdict"].upper().strip(),
                "timestamp_triaged": row.get("timestamp_triaged", ""),
                "notes": row.get("notes", "")
            }

    # Build per-inject results
    results = []
    for event in gt["events"]:
        if event["label"] == "NOISE":
            continue  # noise không được scored

        truth = event["label"]  # TP hoặc FP
        ans = answers.get(event["id"])

        if not ans:
            classification = "MISSED"  # không trả lời = bỏ sót
            verdict = "—"
        else:
            verdict = ans["verdict"]
            if truth == "TP" and verdict == "TP":
                classification = "TP"  # true positive (correct)
            elif truth == "TP" and verdict in ("FP", "SUSPICIOUS"):
                classification = "FN"  # false negative (CRITICAL)
            elif truth == "FP" and verdict == "FP":
                classification = "TN"  # true negative
            elif truth == "FP" and verdict == "TP":
                classification = "FP"  # false positive (wasted escalation)
            else:
                classification = "UNKNOWN"

        # Compute time-to-triage nếu có timestamp
        ttt_sec = None
        ts_event = parse_iso(event.get("timestamp_start"))
        ts_triaged = parse_iso(ans["timestamp_triaged"]) if ans else None
        if ts_event and ts_triaged:
            ttt_sec = (ts_triaged - ts_event).total_seconds()

        results.append({
            "id": event["id"],
            "truth": truth,
            "verdict": verdict,
            "classification": classification,
            "technique": event.get("technique", "—"),
            "description": event.get("description", ""),
            "rationale": event.get("rationale", ""),
            "lookalike_pair": event.get("lookalike_pair"),
            "ttt_sec": ttt_sec,
            "notes": ans["notes"] if ans else ""
        })

    # Aggregate metrics
    counts = {"TP": 0, "FN": 0, "TN": 0, "FP": 0, "MISSED": 0, "UNKNOWN": 0}
    for r in results:
        counts[r["classification"]] = counts.get(r["classification"], 0) + 1

    # MISSED đếm như FN nếu truth là TP, như FP-miss nếu truth là FP
    missed_tp = sum(1 for r in results if r["classification"] == "MISSED" and r["truth"] == "TP")
    missed_fp = sum(1 for r in results if r["classification"] == "MISSED" and r["truth"] == "FP")

    effective_tp = counts["TP"]
    effective_fn = counts["FN"] + missed_tp
    effective_tn = counts["TN"] + missed_fp  # không escalate ngay = không sai về FP
    effective_fp = counts["FP"]

    recall = effective_tp / (effective_tp + effective_fn) if (effective_tp + effective_fn) > 0 else 0
    precision = effective_tp / (effective_tp + effective_fp) if (effective_tp + effective_fp) > 0 else 0
    f1 = 2 * precision * recall / (precision + recall) if (precision + recall) > 0 else 0

    ttt_values = [r["ttt_sec"] for r in results if r["ttt_sec"] is not None]
    mttt = sum(ttt_values) / len(ttt_values) if ttt_values else None

    metrics = {
        "TP": effective_tp,
        "FN": effective_fn,
        "TN": effective_tn,
        "FP": effective_fp,
        "recall": round(recall, 3),
        "precision": round(precision, 3),
        "f1": round(f1, 3),
        "mttt_sec": round(mttt) if mttt else None,
        "total_scored": len(results)
    }

    # Generate HTML
    html_out = render_html(gt, results, metrics, answers_path)
    Path(output_path).parent.mkdir(parents=True, exist_ok=True)
    with open(output_path, "w") as f:
        f.write(html_out)

    # Console summary
    print("=" * 60)
    print(f"Session: {gt['session_id']}")
    print(f"Analyst answers: {answers_path}")
    print(f"Confusion matrix:")
    print(f"               Pred TP   Pred FP")
    print(f"  Actual TP    {effective_tp:>6}    {effective_fn:>6}  ← FN ({effective_fn} missed!)")
    print(f"  Actual FP    {effective_fp:>6}    {effective_tn:>6}")
    print(f"")
    print(f"  Recall    = {recall:.2%}  (mục tiêu ≥ 95%)")
    print(f"  Precision = {precision:.2%}  (mục tiêu ≥ 70%)")
    print(f"  F1        = {f1:.2%}")
    if mttt:
        print(f"  MTTT      = {mttt:.0f}s  (≈ {mttt/60:.1f} min)")
    print("=" * 60)
    print(f"HTML scorecard: {output_path}")
    return metrics


def render_html(gt, results, metrics, answers_path):
    """Render HTML scorecard."""
    rows = []
    for r in results:
        cls_color = {
            "TP": "#10b981",      # xanh - correct
            "TN": "#10b981",
            "FN": "#dc2626",      # đỏ - critical miss
            "FP": "#f59e0b",      # cam - false alarm
            "MISSED": "#6b7280",  # xám
            "UNKNOWN": "#6b7280"
        }.get(r["classification"], "#6b7280")

        ttt_str = f"{r['ttt_sec']:.0f}s" if r["ttt_sec"] else "—"
        rationale = html.escape(r["rationale"] or "")
        notes = html.escape(r["notes"] or "")

        rows.append(f"""
        <tr>
            <td>{r['id']}</td>
            <td>{r['truth']}</td>
            <td>{r['verdict']}</td>
            <td style="background:{cls_color};color:white;font-weight:600;text-align:center;">
                {r['classification']}
            </td>
            <td><code>{r['technique']}</code></td>
            <td>{ttt_str}</td>
            <td style="font-size:0.85em;color:#555;">{notes}</td>
            <td style="font-size:0.85em;color:#777;">{rationale}</td>
        </tr>
        """)

    # Color metric so với target
    recall_color = "#10b981" if metrics["recall"] >= 0.95 else "#dc2626"
    prec_color   = "#10b981" if metrics["precision"] >= 0.70 else "#f59e0b"

    return f"""<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="UTF-8">
<title>SOC Lab Scorecard — {gt['session_id']}</title>
<style>
  body {{ font-family: -apple-system, BlinkMacSystemFont, sans-serif;
         max-width: 1200px; margin: 2em auto; padding: 0 1em; color: #1f2937; }}
  h1 {{ border-bottom: 3px solid #1e40af; padding-bottom: .3em; }}
  .metrics {{ display: grid; grid-template-columns: repeat(4, 1fr); gap: 1em; margin: 2em 0; }}
  .metric {{ background: #f3f4f6; padding: 1em; border-radius: 8px; text-align: center; }}
  .metric .value {{ font-size: 2em; font-weight: 700; }}
  .metric .label {{ font-size: 0.85em; color: #6b7280; text-transform: uppercase; }}
  .matrix {{ display: inline-grid; grid-template-columns: auto 1fr 1fr;
            gap: 4px; margin: 1em 0; }}
  .matrix > div {{ padding: .8em 1.5em; border-radius: 4px; text-align: center; }}
  .matrix .header {{ background: #1e40af; color: white; font-weight: 600; }}
  .matrix .label {{ background: #374151; color: white; font-weight: 600; }}
  .matrix .correct {{ background: #d1fae5; }}
  .matrix .wrong {{ background: #fee2e2; }}
  .matrix .number {{ font-size: 1.6em; font-weight: 700; }}
  table {{ width: 100%; border-collapse: collapse; margin-top: 1em; }}
  th, td {{ padding: .6em .8em; text-align: left; border-bottom: 1px solid #e5e7eb; }}
  th {{ background: #1e40af; color: white; }}
  code {{ background: #f3f4f6; padding: 2px 6px; border-radius: 4px; font-size: 0.85em; }}
</style>
</head>
<body>

<h1>SOC Lab Scorecard</h1>
<p>
  <strong>Session:</strong> {gt['session_id']} ·
  <strong>Date:</strong> {gt.get('timestamp_start','—')[:10]} ·
  <strong>Analyst:</strong> {Path(answers_path).stem}
</p>

<h2>Confusion matrix</h2>
<div class="matrix">
  <div class="header"></div>
  <div class="header">Pred TP (escalate)</div>
  <div class="header">Pred FP (close)</div>
  <div class="label">Actual TP</div>
  <div class="correct number">{metrics['TP']}</div>
  <div class="wrong number">{metrics['FN']}<br><small>FN — CRITICAL</small></div>
  <div class="label">Actual FP</div>
  <div class="wrong number">{metrics['FP']}<br><small>FP — wasted</small></div>
  <div class="correct number">{metrics['TN']}</div>
</div>

<h2>Metrics</h2>
<div class="metrics">
  <div class="metric">
    <div class="value" style="color:{recall_color}">{metrics['recall']:.0%}</div>
    <div class="label">Recall (target ≥95%)</div>
  </div>
  <div class="metric">
    <div class="value" style="color:{prec_color}">{metrics['precision']:.0%}</div>
    <div class="label">Precision (target ≥70%)</div>
  </div>
  <div class="metric">
    <div class="value">{metrics['f1']:.0%}</div>
    <div class="label">F1 score</div>
  </div>
  <div class="metric">
    <div class="value">{metrics['mttt_sec'] or '—'}{('s' if metrics['mttt_sec'] else '')}</div>
    <div class="label">Mean Time-to-Triage</div>
  </div>
</div>

<h2>Per-inject breakdown</h2>
<table>
  <thead>
    <tr>
      <th>Inject ID</th><th>Truth</th><th>Verdict</th><th>Result</th>
      <th>Technique</th><th>TTT</th>
      <th>Analyst notes</th><th>Rationale (ground truth)</th>
    </tr>
  </thead>
  <tbody>
    {''.join(rows)}
  </tbody>
</table>

<h2>Debrief priorities</h2>
<ul>
  <li><strong>FN ({metrics['FN']}):</strong> Đây là attack thật bị bỏ sót. Review rationale của những inject này với analyst.</li>
  <li><strong>FP escalations ({metrics['FP']}):</strong> Lãng phí thời gian Tier 2. Review look-alike pairs.</li>
  <li><strong>Look-alike pairs:</strong> Mỗi cặp INJ-x ↔ INJ-y dạy phân biệt benign vs malicious. Hỏi analyst tại sao quyết định khác nhau.</li>
</ul>

<p style="color:#6b7280;font-size:0.85em;margin-top:3em;">
  Generated {datetime.now().strftime('%Y-%m-%d %H:%M')}.
  Compliance mapping: ISO 27001:2022 A.5.24 · PCI DSS v4.0 Req 12.10.4 · NHNN TT 09/2020 Điều 47.
</p>

</body>
</html>"""


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--ground-truth", required=True)
    p.add_argument("--answers", required=True)
    p.add_argument("--output", required=True)
    args = p.parse_args()

    if not Path(args.ground_truth).exists():
        print(f"ERROR: ground truth not found: {args.ground_truth}", file=sys.stderr)
        sys.exit(1)
    if not Path(args.answers).exists():
        print(f"ERROR: answers CSV not found: {args.answers}", file=sys.stderr)
        sys.exit(1)

    score(args.ground_truth, args.answers, args.output)


if __name__ == "__main__":
    main()
