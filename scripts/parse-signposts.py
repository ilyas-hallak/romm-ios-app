#!/usr/bin/env python3
"""Summarizes a .trace recorded by measure-ps1-threads.sh: per-signpost-name
median/p95/p99 duration and a count of frames over the 16.7ms (60fps) budget.

Usage: scripts/parse-signposts.py <trace-path> [trace-path ...]

xctrace's exported XML schema names have moved between Xcode versions, so
this locates the os_signpost table by searching the trace's own
table-of-contents for a schema whose name mentions "signpost", rather than
hardcoding one. Run once against a real trace before relying on the numbers:
it prints the schema and the first few raw rows it found, so a field that
parsed wrong is obvious immediately rather than silently mis-measured.
"""
import re
import statistics
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

FRAME_BUDGET_MS = 1000.0 / 60.0


def xctrace_export(trace_path: str, xpath: str | None, out_path: str) -> None:
    cmd = ["xcrun", "xctrace", "export", "--input", trace_path, "--output", out_path]
    cmd += ["--toc"] if xpath is None else ["--xpath", xpath]
    subprocess.run(cmd, check=True)


def find_signpost_schemas(toc_path: str) -> list[str]:
    toc = ET.parse(toc_path).getroot()
    schemas = {
        table.get("schema")
        for table in toc.iter("table")
        if table.get("schema") and re.search("signpost", table.get("schema"), re.I)
    }
    return sorted(schemas)


def extract_rows(data_path: str) -> list[dict]:
    root = ET.parse(data_path).getroot()
    rows = []
    for row in root.iter("row"):
        fields = {}
        for child in row:
            tag = child.tag
            text = (child.text or "").strip()
            fmt = child.get("fmt")
            if fmt:
                text = fmt
            fields[tag] = text
        rows.append(fields)
    return rows


def parse_ms(value: str) -> float | None:
    """xctrace formats durations like '12.3 ms' or '1.2 s'."""
    m = re.match(r"([\d.]+)\s*(ms|s|us)?", value or "")
    if not m:
        return None
    n = float(m.group(1))
    unit = m.group(2) or "ms"
    return n * {"ms": 1.0, "s": 1000.0, "us": 0.001}[unit]


def signpost_name(row: dict) -> str | None:
    for key in ("signpost-name", "name", "message"):
        if row.get(key):
            return row[key]
    return None


def signpost_duration_ms(row: dict) -> float | None:
    for key in ("duration", "weight"):
        if row.get(key):
            ms = parse_ms(row[key])
            if ms is not None:
                return ms
    return None


def summarize(name: str, durations_ms: list[float]) -> str:
    if not durations_ms:
        return f"{name}: no samples"
    durations_ms.sort()
    over_budget = sum(1 for d in durations_ms if d > FRAME_BUDGET_MS)
    p95 = durations_ms[int(len(durations_ms) * 0.95) - 1]
    p99 = durations_ms[int(len(durations_ms) * 0.99) - 1]
    return (
        f"{name:<14} n={len(durations_ms):<6} "
        f"median={statistics.median(durations_ms):6.2f}ms  "
        f"p95={p95:6.2f}ms  p99={p99:6.2f}ms  "
        f">{FRAME_BUDGET_MS:.1f}ms={over_budget} ({100*over_budget/len(durations_ms):.1f}%)"
    )


def main(trace_paths: list[str]) -> None:
    for trace_path in trace_paths:
        print(f"\n== {trace_path} ==")
        with tempfile.TemporaryDirectory() as tmp:
            toc_path = f"{tmp}/toc.xml"
            xctrace_export(trace_path, None, toc_path)
            schemas = find_signpost_schemas(toc_path)
            if not schemas:
                print("no signpost-ish schema found in this trace's table of contents;")
                print("inspect it by hand: xcrun xctrace export --input", trace_path, "--toc")
                continue

            by_name: dict[str, list[float]] = {}
            for schema in schemas:
                data_path = f"{tmp}/{schema}.xml"
                xpath = f'/trace-toc/run[@number="1"]/data/table[@schema="{schema}"]'
                xctrace_export(trace_path, xpath, data_path)
                rows = extract_rows(data_path)
                print(f"schema '{schema}': {len(rows)} rows, e.g. {rows[:2]}")
                for row in rows:
                    name = signpost_name(row)
                    ms = signpost_duration_ms(row)
                    if name and ms is not None:
                        by_name.setdefault(name, []).append(ms)

            if not by_name:
                print("rows were found but name/duration fields did not match any of the")
                print("expected keys; adjust signpost_name()/signpost_duration_ms() above")
                print("against the raw row printed and re-run.")
                continue

            for name in ("tick", "retro_run", "video", "audio", "input poll"):
                if name in by_name:
                    print(summarize(name, by_name[name]))
            for name, durations in by_name.items():
                if name not in ("tick", "retro_run", "video", "audio", "input poll"):
                    print(summarize(name, durations))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(f"usage: {sys.argv[0]} <trace-path> [trace-path ...]")
    main(sys.argv[1:])
