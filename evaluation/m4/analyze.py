#!/usr/bin/env python3
"""Summarize paired raw records and generate comparison tables and SVG figures."""
import argparse
import collections
import csv
import html
import json
import statistics
from pathlib import Path


def dump(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n")


def median_iqr(values):
    if not values:
        return None, None
    return (statistics.median(values),
            statistics.quantiles(values, n=4, method="inclusive")[2] -
            statistics.quantiles(values, n=4, method="inclusive")[0] if len(values) > 1 else None)


def bars(path, title, entries, unit):
    width, line = 980, 27
    scale = max((v for _, v in entries), default=1) or 1
    height = 55 + line * len(entries)
    svg = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}">',
           '<rect width="100%" height="100%" fill="white"/>',
           f'<text x="12" y="22" font-size="16">{html.escape(title)}</text>']
    for i, (name, value) in enumerate(entries):
        y = 40 + i * line
        length = value / scale * 480
        svg.extend([f'<text x="12" y="{y+14}" font-size="12">{html.escape(name)}</text>',
                    f'<rect x="325" y="{y}" width="{length:.1f}" height="17" fill="#356b9a"/>',
                    f'<text x="{335+length:.1f}" y="{y+14}" font-size="12">{value:.3f} {unit}</text>'])
    path.write_text("\n".join(svg + ["</svg>"]))


def analyze(study, out):
    out.mkdir(parents=True, exist_ok=True)
    raw = json.loads((study / "paired/raw.json").read_text())
    groups = collections.defaultdict(dict)
    for r in raw:
        if not r["warmup"]:
            groups[(r["case"], r["repetition"])][r["tool"]] = r
    rows, ratios, exclusions = [], [], []
    for (case, rep), tools in sorted(groups.items()):
        valid = (set(tools) == {"rmc", "lf-verifier", "lf-runtime"} and
                 all(r["status"] == "completed" and r.get("aligned") for r in tools.values()) and
                 tools["rmc"].get("verdict") == tools["lf-verifier"].get("verdict"))
        if not valid:
            exclusions.append({"case": case, "repetition": rep, "tools": {
                k: {"status": v["status"], "aligned": v.get("aligned"), "verdict": v.get("verdict")}
                for k, v in tools.items()}})
            continue
        ratios.append({"case": case, "repetition": rep,
                       "rmcOverLfVerifierWall": tools["rmc"]["wallSeconds"] /
                       tools["lf-verifier"]["wallSeconds"]})
        for tool, r in tools.items():
            rows.append({"case": case, "repetition": rep, "tool": tool,
                         "wallSeconds": r["wallSeconds"], "peakRssKiB": r["peakRssKiB"]})
    aggregates = []
    for case, tool in sorted({(r["case"], r["tool"]) for r in rows}):
        rs = [r for r in rows if (r["case"], r["tool"]) == (case, tool)]
        wall, wi = median_iqr([r["wallSeconds"] for r in rs])
        rss, ri = median_iqr([r["peakRssKiB"] for r in rs if r["peakRssKiB"] is not None])
        aggregates.append({"case": case, "tool": tool, "n": len(rs), "wallMedian": wall,
                           "wallIqr": wi, "rssKiBMedian": rss, "rssKiBIqr": ri})
    ratio_summary = []
    for case in sorted({r["case"] for r in ratios}):
        med, iqr = median_iqr([r["rmcOverLfVerifierWall"] for r in ratios if r["case"] == case])
        ratio_summary.append({"case": case, "median": med, "iqr": iqr})
    dump(out / "aggregates.json", aggregates)
    dump(out / "paired-ratios.json", {"ratios": ratios, "summary": ratio_summary, "excluded": exclusions})
    matrix = []
    for case in sorted({r["case"] for r in raw}):
        rs = [r for r in raw if r["case"] == case and not r["warmup"]]
        matrix.append({"case": case,
                       "rmc": ", ".join(sorted({r.get("verdict", "unknown") for r in rs if r["tool"] == "rmc"})),
                       "lfVerifier": ", ".join(sorted({r.get("verdict", "unknown") for r in rs if r["tool"] == "lf-verifier"})),
                       "nativeAligned": sum(bool(r.get("aligned")) for r in rs if r["tool"] == "lf-runtime"),
                       "nativeRuns": sum(r["tool"] == "lf-runtime" for r in rs)})
    with (out / "verdict-matrix.csv").open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(matrix[0]))
        w.writeheader()
        w.writerows(matrix)
    with (out / "aggregates.csv").open("w", newline="") as f:
        if aggregates:
            w = csv.DictWriter(f, fieldnames=list(aggregates[0]))
            w.writeheader()
            w.writerows(aggregates)
    bars(out / "wall.svg", "Aligned runs: median wall time",
         [(r["case"] + " / " + r["tool"], r["wallMedian"]) for r in aggregates], "s")
    bars(out / "rss.svg", "Aligned runs: median peak RSS",
         [(r["case"] + " / " + r["tool"], r["rssKiBMedian"] / 1024)
          for r in aggregates if r["rssKiBMedian"] is not None], "MiB")
    if (study / "original/summary.json").exists():
        original = json.loads((study / "original/summary.json").read_text())
        counts = collections.Counter(r["verdict"] for r in original)
        dump(out / "original-verdict-counts.json", dict(counts))
        bars(out / "original.svg", "Original LF annotations: observed tool outcomes",
             sorted(counts.items()), "files")
    audit = Path(__file__).resolve().parents[2] / "docs/lf-verification/m3-audit.json"
    if audit.exists():
        stages = collections.Counter(r["stage"] for r in json.loads(audit.read_text())["rows"])
        bars(out / "coverage.svg", "Coverage by scope: corpus audit and selected study",
             [("Corpus files", sum(stages.values())),
              ("Frontend parsed", sum(stages.values()) - stages["parse-rejected"]),
              ("Stable source runs", stages["source-ran"]),
              ("Selected distinct certified files", len({r["case"].rsplit("-", 1)[0] for r in rows}))],
             "files")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--study", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    if ("evidenceSchema" in json.loads((args.study / "environment.json").read_text()) or
            any("bundle" in row for row in json.loads((args.study / "paired/raw.json").read_text()))):
        import sys
        sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "m5"))
        from validate import validate
        validate(args.study.resolve())
    analyze(args.study, args.out)
