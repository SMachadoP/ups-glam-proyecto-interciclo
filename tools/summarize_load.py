"""Consolida CSV nativo de k6. Latencia solo de imágenes completadas; excluye warmup."""

import argparse, csv, json, statistics
from pathlib import Path

p = argparse.ArgumentParser()
p.add_argument("csv")
p.add_argument("--out", default="results/load_report")
a = p.parse_args()
groups = {}
with open(a.csv, newline="", encoding="utf-8") as f:
    for row in csv.DictReader(f):
        phase = row.get("phase", "")
        # k6 puede exportar etiquetas adicionales en extra_tags.
        if not phase:
            for item in row.get("extra_tags", "").split(","):
                if item.startswith("phase="):
                    phase = item.split("=", 1)[1]
        if not phase or phase == "warmup":
            continue
        g = groups.setdefault(
            phase,
            {
                "times": [],
                "started_images": 0,
                "completed_images": 0,
                "failed_images": 0,
                "rejected_images": 0,
                "incomplete_images": 0,
                "timestamps": [],
            },
        )
        name = row["metric_name"]
        value = float(row["metric_value"])
        if name == "processing_ms":
            g["times"].append(value)
        if name in g and name != "times" and isinstance(g[name], int):
            g[name] += int(value)
        if name in (
            "started_images",
            "completed_images",
            "failed_images",
            "rejected_images",
            "incomplete_images",
        ):
            g["timestamps"].append(float(row["timestamp"]))
report = []
for phase, g in groups.items():
    t = sorted(g["times"])
    n = len(t)

    def quantile(q):
        if not t:
            return None
        index = (n - 1) * q
        lo = int(index)
        hi = min(n - 1, lo + 1)
        return t[lo] + (t[hi] - t[lo]) * (index - lo)

    # Un intento sin evento terminal (p. ej. interrupción de VU) también es incompleto.
    accounted = (
        g["completed_images"]
        + g["failed_images"]
        + g["rejected_images"]
        + g["incomplete_images"]
    )
    g["incomplete_images"] += max(0, g["started_images"] - accounted)
    window = (
        max(g["timestamps"]) - min(g["timestamps"]) if len(g["timestamps"]) > 1 else 0
    )
    report.append(
        dict(
            phase=phase,
            median_ms=quantile(0.5),
            p95_ms=quantile(0.95),
            window_seconds=window,
            successful_images_per_second=(
                g["completed_images"] / window if window > 0 else None
            ),
            error_fraction=(
                (g["failed_images"] + g["rejected_images"] + g["incomplete_images"])
                / g["started_images"]
                if g["started_images"]
                else None
            ),
            **{
                k: g[k]
                for k in (
                    "started_images",
                    "completed_images",
                    "failed_images",
                    "rejected_images",
                    "incomplete_images",
                )
            }
        )
    )
root = Path(a.out)
root.mkdir(parents=True, exist_ok=True)
(root / "summary.json").write_text(json.dumps(report, indent=2))
if report:
    with (root / "summary.csv").open("w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=report[0].keys())
        writer.writeheader()
        writer.writerows(report)
print(root)
