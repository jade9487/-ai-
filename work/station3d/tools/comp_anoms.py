#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""異常細分工具：讀 .playtest/competition/<name>/results.jsonl，按代碼/席次/角色/intent/位置分類。

用法：python tools/comp_anoms.py <name> [--code STUCK_MOVEMENT] [--top 25] [--show 12]
注意：results.jsonl 每場只保留前 18 筆異常（anomalies 陣列），總次數看 anom_counts。
"""
from __future__ import annotations
import argparse, json, re, sys, io
from collections import Counter, defaultdict
from pathlib import Path

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")
ROOT = Path(__file__).resolve().parent.parent
COMP = ROOT / ".playtest" / "competition"
SHORT = {"wave_warden": "波紋司", "cerberus": "三頭犬", "revenant": "活屍", "rockwall_guardian": "磐岩",
         "knight": "騎士", "gale_feather": "風羽", "sage": "賢者", "ascetic": "苦行", "base_runner": "基礎"}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("name")
    ap.add_argument("--code", default="")
    ap.add_argument("--top", type=int, default=20)
    ap.add_argument("--show", type=int, default=10)
    a = ap.parse_args()
    rows = [json.loads(l) for l in (COMP / a.name / "results.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
    rows = [r for r in rows if "error" not in r]
    codes = Counter()
    for r in rows:
        for c, n in r.get("anom_counts", {}).items():
            codes[c] += n
    print(f"== {a.name}: {len(rows)} 場；異常總數 {sum(codes.values())}；代碼 {dict(codes)}")
    by_intent = defaultdict(Counter)
    by_act = defaultdict(Counter)
    by_pos = defaultdict(Counter)
    by_role = defaultdict(Counter)
    samples = defaultdict(list)
    for r in rows:
        hid = r["hunter"]
        sq = r["survivors"]
        for an in r.get("anomalies", []):
            code = an["code"]
            if a.code and code != a.code:
                continue
            actor = an.get("actor", "?")
            msg = an.get("msg", "")
            role = hid if actor == "R" else (sq[int(actor[1:]) - 1] if len(actor) > 1 and actor[1:].isdigit() else actor)
            by_role[code][SHORT.get(role, role)] += 1
            m = re.search(r"intent=([A-Za-z_0-9]+)", msg)
            if m:
                by_intent[code][m.group(1)] += 1
            m2 = re.search(r"act=([A-Za-z_0-9\-]+)", msg)
            if m2:
                by_act[code][m2.group(1)] += 1
            m3 = re.search(r"位置 \(([\d.]+), ([\d.]+)\)", msg)
            if m3:
                by_pos[code][(round(float(m3.group(1))), round(float(m3.group(2))))] += 1
            if len(samples[code]) < a.show:
                samples[code].append(f"{an.get('t', '?')}s [{an.get('sev','')[:4]}] {actor}({SHORT.get(role, role)}) {r['id']}: {msg}")
    for code in codes:
        if a.code and code != a.code:
            continue
        print(f"\n#### {code}（總 {codes[code]}）")
        print("  角色:", dict(by_role[code].most_common()))
        if by_intent[code]:
            print("  intent:", dict(by_intent[code].most_common(a.top)))
        if by_act[code]:
            print("  act:", dict(by_act[code].most_common(a.top)))
        if by_pos[code]:
            print("  位置(tile):", ", ".join(f"{k}x{v}" for k, v in by_pos[code].most_common(a.top)))
        for s in samples[code]:
            print("   -", s)
    return 0


if __name__ == "__main__":
    sys.exit(main())
