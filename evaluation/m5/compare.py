#!/usr/bin/env python3
"""Compare two independently validated M5 studies without pooling timings."""
import argparse
import collections
import json
from pathlib import Path
import statistics
import tarfile


def load_baseline(archive):
    with tarfile.open(archive, "r:gz") as tar:
        def read(name):
            return json.load(tar.extractfile("pilot/" + name))
        return read("environment.json"), read("paired/raw.json")


def compare(archive, study):
    baseline_env, baseline = load_baseline(archive)
    env = json.loads((study / "environment.json").read_text())
    records = json.loads((study / "paired/raw.json").read_text())
    if baseline_env.get("inputPlanSha256") != env.get("inputPlanSha256"):
        raise ValueError("input plans differ")
    fields = ("seed", "repetitions", "warmups", "timeoutSeconds", "rmcSha256")
    if any(baseline_env[k] != env[k] for k in fields):
        raise ValueError("measurement protocol differs")

    def index(rows):
        result = {}
        for row in rows:
            key = (row["case"], row["repetition"], row["tool"])
            if key in result:
                raise ValueError(f"duplicate record {key}")
            result[key] = row
        return result

    left, right = index(baseline), index(records)
    differences = []
    if left.keys() != right.keys():
        differences.append({"missing": sorted(left.keys() - right.keys()),
                            "extra": sorted(right.keys() - left.keys())})
    for key in sorted(left.keys() & right.keys()):
        for field in ("status", "verdict", "aligned", "observations"):
            if left[key].get(field) != right[key].get(field):
                differences.append({"record": key, "field": field,
                                    "baseline": left[key].get(field),
                                    "replication": right[key].get(field)})

    times = collections.defaultdict(lambda: [[], []])
    for side, rows in enumerate((baseline, records)):
        for row in rows:
            if (not row["warmup"] and row["status"] == "completed" and
                    row.get("aligned") and row.get("wallSeconds") is not None):
                times[(row["case"], row["tool"])][side].append(row["wallSeconds"])
    summaries = []
    for (case, tool), (a, b) in sorted(times.items()):
        ma = statistics.median(a) if a else None
        mb = statistics.median(b) if b else None
        summaries.append({"case": case, "tool": tool, "baselineN": len(a),
                          "replicationN": len(b), "baselineMedianSeconds": ma,
                          "replicationMedianSeconds": mb,
                          "replicationOverBaseline": mb / ma if ma and mb is not None else None})
    return {"baselineRepository": baseline_env.get("repository"),
            "replicationRepository": env.get("repository"),
            "baselinePlatform": baseline_env.get("platform"),
            "replicationPlatform": env.get("platform"),
            "differences": differences, "timingComparisons": summaries,
            "interpretation": "Timing ratios are descriptive across hosts. Each study must be validated separately."}


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--baseline", type=Path, required=True)
    ap.add_argument("--study", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    result = compare(args.baseline, args.study)
    args.out.write_text(json.dumps(result, indent=2) + "\n")
    if result["differences"]:
        raise SystemExit("Logical or observation differences found; inspect the comparison.")
    print("All logical outcomes and native observations agree.")
