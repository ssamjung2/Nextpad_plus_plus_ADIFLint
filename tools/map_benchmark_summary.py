#!/usr/bin/env python3
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
"""The Map benchmark's runs summed up: for each scenario, the median over the runs of its frames' median, 95th percentile and
worst (tools/map-benchmark.sh writes one TSV a run), the runs' spread, and where the frame goes (each interval's mean, nested ones
taken out of the one they are in).

    map_benchmark_summary.py OUT RUN.tsv...      OUT.md and OUT.tsv
"""
import csv
import statistics
import sys
from collections import defaultdict

# Intervals inside others (Panels/Map/MapSignposts.h): a parent's own time is its time less theirs. The layers' caches' misses
# (Panels/Map/MapCaches.h) are inside the layer that fills them.
# The picture's layers (Panels/Map/MapLayerTable.h): each layer's drawing ("layer.NAME") holds its parts' intervals, and a frame's
# drawRect is its layers' drawings (by Night the map layer's holds drawMap, the bitmap's).
LAYERS = ["layer." + n for n in ("ground", "map", "sky", "lines", "spotlines", "markers", "live", "selection", "inhand",
                               "hover", "chrome")]
CHILDREN = {
    "drawRect": ["drawMap", "nightRecolour", "nightShow"] + LAYERS,
    "drawBase": ["drawRelief", "projectedLayer", "detailPath"],
    "drawDxccLand": ["landProjected"],
    "drawWorkedAreas": ["areasProjected"],
    "drawOverlays": ["outlinesProjected", "overlayNamesMeasured"],
    "drawLines": ["linesMade", "linesProjected"],
    "drawSquares": ["squaresProjected"],
    "drawPrograms": ["programsPlaced"],
    "drawParkLabelsIn": ["parkLabelsPlaced"],
    "drawLegend": ["legendSummed"],
}
NOT_IN_DRAWMAP = {"drawRect", "drawMap", "nightRecolour", "nightShow"} | {k for kids in CHILDREN.values() for k in kids} | set(LAYERS)
# The frame's own measures, and a gesture's end and the list's refill (not intervals inside a frame; the end's own intervals are
# "end:NAME"); the set "sharp"'s comparison of the turned frame with the sharp one (% of the pixels past 8, 32, 64 levels, the mean).
FRAME = ["frame", "handler", "display", "commit", "refill", "end", "endHandler", "endDisplay", "endCommit", "endLatency", "refillAt",
         "refillsDuring", "footprintMB", "drawn", "turned", "turnedUntil", "degrees", "holdLongest", "holdsOver50", "made",
         "apart8pct", "apart32pct", "apart64pct", "apartMean", "lastTurned"]
# The memory by store (ADIFLINT_BENCH_FOOTPRINT): the footprint tool's categories and the Map's own stores, MB.
MEMORY = ("fp:", "store:")


def read(paths):
    runs = []
    for p in paths:
        rows = defaultdict(dict)
        info = {}
        with open(p, newline="") as f:
            for r in csv.DictReader(f, delimiter="\t"):
                key = r["scenario"]
                info[key] = {k: r[k] for k in ("log", "set", "layers", "projection", "zoom", "palette", "gesture")}
                info[key].setdefault("load", r["load"])
                rows[key][r["measure"]] = {k: float(r[k]) if r[k] not in ("", "nan") else None
                                           for k in ("median_ms", "p95_ms", "worst_ms", "mean_ms")}
                rows[key][r["measure"]]["load"] = r["load"]
        runs.append((rows, info))
    return runs


def med(xs):
    xs = [x for x in xs if x is not None]
    return statistics.median(xs) if xs else None


def num(x, places=1):
    return "" if x is None else f"{x:.{places}f}"


def own_times(means):
    """Each interval's own mean time: nested intervals taken out of their parents; drawMap's own is what its layers leave."""
    own = dict(means)
    for parent, kids in CHILDREN.items():
        if parent in own:
            own[parent] = means[parent] - sum(means.get(k, 0) for k in kids)
    for layer in LAYERS:  # a layer's own: what its parts leave (the parts are in the other intervals)
        own.pop(layer, None)
    if "drawMap" in means:
        layers = sum(v for k, v in means.items() if k not in NOT_IN_DRAWMAP and not k.startswith("handler:") and k not in FRAME)
        own["drawMap"] = means["drawMap"] - layers
    return own


def main():
    out, paths = sys.argv[1], sys.argv[2:]
    runs = read(paths)
    order = list(runs[0][0].keys())
    for rows, _ in runs[1:]:
        order += [k for k in rows if k not in order]
    info = {}
    for _, i in runs:
        info.update(i)
    tsv = open(out + ".tsv", "w")
    tsv.write("scenario\tlog\tset\tlayers\tprojection\tzoom\tpalette\tgesture\tmeasure\truns\t"
              "median_ms\tp95_ms\tworst_ms\tmean_ms\tspread_pct\tloads\n")
    lines = []
    for key in order:
        measures = set()
        for rows, _ in runs:
            measures |= set(rows.get(key, {}).keys())
        summary = {}
        for m in sorted(measures):
            got = [rows[key][m] for rows, _ in runs if key in rows and m in rows[key]]
            meds = [g["median_ms"] for g in got if g["median_ms"] is not None]
            s = {
                "runs": len(got),
                "median": med(meds),
                "p95": med([g["p95_ms"] for g in got]),
                "worst": med([g["worst_ms"] for g in got]),
                "mean": med([g["mean_ms"] for g in got]),
                "spread": (100 * (max(meds) - min(meds)) / statistics.median(meds)) if len(meds) > 1 and statistics.median(meds) > 0 else None,
                "loads": ";".join(g["load"].split(" ")[0] for g in got),
            }
            summary[m] = s
            i = info[key]
            tsv.write("\t".join([key, i["log"], i["set"], i["layers"], i["projection"], i["zoom"], i["palette"], i["gesture"], m, str(s["runs"]),
                                 num(s["median"], 3), num(s["p95"], 3), num(s["worst"], 3), num(s["mean"], 3), num(s["spread"], 1),
                                 s["loads"]]) + "\n")
        means = {m: s["mean"] for m, s in summary.items()
                 if s["mean"] is not None and m not in FRAME and not m.startswith(("handler:", "end:") + MEMORY)}
        own = own_times(means)
        draw = means.get("drawRect")
        top = sorted(((v, k) for k, v in own.items() if k != "drawRect" and v > 0.05), reverse=True)[:5]
        tops = ", ".join(f"{k} {v:.1f}" + (f" ({100 * v / draw:.0f}%)" if draw else "") for v, k in top)
        f = summary.get("frame", {})
        lines.append((key, f, summary, draw, tops))
    with open(out + ".md", "w") as md:
        md.write(f"# Map benchmark: {len(runs)} runs\n\n")
        md.write("Each scenario: a warm-up frame, then 60 steps, each an event handled, the map displayed and committed. "
                 "Median, p95 and worst: the frames', in ms, each the median of the runs' (spread: the runs' medians, highest less lowest, "
                 "as a share of their median). Budget: 16.7 ms a frame at 60 Hz, 8.3 ms at 120 Hz. Where it goes: each interval's own "
                 "mean time in the frame (nested ones taken out), and its share of drawRect.\n\n")
        md.write("| Scenario | Median | p95 | Worst | Spread % | drawRect | Handler | Commit | Refill | End | End latency | Refill at | "
                 "Drawn | Turned | Longest hold | Where it goes (ms, % of drawRect) |\n")
        md.write("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n")
        for key, f, summary, draw, tops in lines:
            md.write(f"| {key} | {num(f.get('median'))} | {num(f.get('p95'))} | {num(f.get('worst'))} | {num(f.get('spread'), 0)} | "
                     f"{num(summary.get('drawRect', {}).get('median'))} | {num(summary.get('handler', {}).get('median'), 2)} | "
                     f"{num(summary.get('commit', {}).get('median'), 2)} | {num(summary.get('refill', {}).get('median'))} | "
                     f"{num(summary.get('end', {}).get('median'))} | {num(summary.get('endLatency', {}).get('median'))} | "
                     f"{num(summary.get('refillAt', {}).get('median'))} | {num(summary.get('drawn', {}).get('median'), 0)} | "
                     f"{num(summary.get('turned', {}).get('median'), 0)} | {num(summary.get('holdLongest', {}).get('median'))} | {tops} |\n")
        sharp = [(key, summary) for key, _, summary, _, _ in lines if "apart32pct" in summary]
        if sharp:
            md.write("\n## The turned frame against the sharp one (the set \"sharp\")\n\nThe share of the picture's pixels more than 8, 32 "
                     "and 64 levels apart (the largest of red, green and blue), and the mean: the median of the runs (the lowest and highest).\n\n"
                     "| Scenario | Runs | Last step turned (runs) | Past 8 (%) | Past 32 (%) | Past 64 (%) | Mean |\n|---|---|---|---|---|---|---|\n")
            for key, summary in sharp:
                def cell(m):
                    got = [rows[key][m]["median_ms"] for rows, _ in runs if key in rows and m in rows[key] and rows[key][m]["median_ms"] is not None]
                    return f"{num(med(got), 2)} ({num(min(got), 2)} to {num(max(got), 2)})" if got else ""
                turned = [rows[key]["lastTurned"]["median_ms"] for rows, _ in runs if key in rows and "lastTurned" in rows[key]]
                md.write(f"| {key} | {summary['apart32pct']['runs']} | {sum(1 for t in turned if t)} of {len(turned)} | {cell('apart8pct')} | "
                         f"{cell('apart32pct')} | {cell('apart64pct')} | {cell('apartMean')} |\n")


if __name__ == "__main__":
    main()
