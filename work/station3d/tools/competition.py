#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""封界競技 BO1 自主陪練／情蒐工作台（純 stdlib）。

用法（在 work/station3d 目錄下）：
  python tools/competition.py run --name baseline --seeds 101,102,103 --workers 10
  python tools/competition.py run --name baseline --resume              # 補跑缺的場次並重算摘要
  python tools/competition.py run --name trait --seeds 101,102 --traits blink,teleport
  python tools/competition.py summary --name baseline
  python tools/competition.py diff --before baseline --after trained

工作流程：產生 jobs（2 裁決者 × 15 組 BO1 四人陣容 × 種子）→ 切成 N 個 shard →
並行啟動 N 個 Godot headless（scripts/arena_comp.gd，逐場用 ReplayIO 黑盒子稽核，
有異常或 job.save 時存 replay 到 .playtest/competition/<name>/replays/）→
合併 JSONL → 產生 summary.json / SUMMARY.md / run.log。
"""
from __future__ import annotations

import argparse
import itertools
import json
import statistics
import subprocess
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent          # work/station3d
COMP_DIR = ROOT / ".playtest" / "competition"
DEFAULT_GODOT = (ROOT.parent.parent / ".local-tools" / "godot-4.6-e5bf42f6" /
                 "Godot_v4.6-stable_win64_console.exe")

HUNTERS = ["wave_warden", "cerberus"]
SURV_POOL = ["revenant", "rockwall_guardian", "knight", "gale_feather", "sage", "ascetic"]
SHORT = {
    "wave_warden": "波紋司", "cerberus": "三頭犬",
    "revenant": "活屍", "rockwall_guardian": "磐岩", "knight": "騎士",
    "gale_feather": "風羽", "sage": "賢者", "ascetic": "苦行",
}


def all_squads() -> list[list[str]]:
    """6 人池取 4 人（= 裁決者禁 2 人）的全部 15 種出戰陣容，依池序排列。"""
    return [list(c) for c in itertools.combinations(SURV_POOL, 4)]


def squad_key(squad: list[str]) -> str:
    return "+".join(SHORT.get(s, s) for s in squad)


def squad_id(squad: list[str]) -> str:
    bans = [s for s in SURV_POOL if s not in squad]
    return "ban_" + "_".join(SHORT.get(s, s) for s in bans)


def build_jobs(args: argparse.Namespace) -> list[dict]:
    seeds = [int(x) for x in str(args.seeds).split(",") if x.strip()]
    hunters = [x.strip() for x in str(args.hunters).split(",") if x.strip()]
    traits = [x.strip() for x in str(args.traits).split(",") if x.strip()]
    squads = all_squads()
    if args.squads == "top4":
        squads = [s for s in squads if "sage" in s and "knight" in s]
    elif args.squads == "hunter-best":
        keep = [x.strip() for x in str(args.only_squads).split(",") if x.strip()]
        if keep:
            squads = [s for s in squads if squad_id(s) in keep]
    difficulty = str(args.difficulty)
    jobs: list[dict] = []
    for trait in traits:
        for seed in seeds:
            for hid in hunters:
                for sq in squads:
                    jid = f"{hid}__{squad_id(sq)}__s{seed}"
                    if len(traits) > 1:
                        jid += "__" + trait
                    jobs.append({
                        "id": jid, "seed": seed, "hunter": hid, "survivors": sq,
                        "difficulty": difficulty, "hunter_trait": trait,
                        "save": bool(args.save_all),
                    })
    if int(args.limit) > 0:
        jobs = jobs[: int(args.limit)]
    return jobs


def run_cmd(args: argparse.Namespace) -> int:
    outdir = COMP_DIR / args.name
    jobs_dir = outdir / "jobs"
    logs_dir = outdir / "logs"
    for d in (outdir, jobs_dir, logs_dir):
        d.mkdir(parents=True, exist_ok=True)
    logf = open(outdir / "run.log", "a", encoding="utf-8")

    def log(msg: str) -> None:
        print(msg, flush=True)
        logf.write(msg + "\n")
        logf.flush()

    jobs = build_jobs(args)
    if not jobs:
        log("no jobs")
        return 1
    existing: dict[str, dict] = {}
    if args.resume:
        for f in sorted(logs_dir.glob("*.jsonl")):
            for line in f.read_text(encoding="utf-8", errors="replace").splitlines():
                line = line.strip()
                if not line:
                    continue
                try:
                    row = json.loads(line)
                except json.JSONDecodeError:
                    continue
                existing[row.get("id", "")] = row
    todo = [j for j in jobs if j["id"] not in existing]
    log(f"[comp] {args.name}: total={len(jobs)} existing={len(existing)} todo={len(todo)} resume={bool(args.resume)}")
    workers = max(1, min(int(args.workers), len(todo))) if todo else 0
    shards: list[list[dict]] = [[] for _ in range(workers)]
    for i, j in enumerate(todo):
        shards[i % workers].append(j)
    godot = str(args.godot) if args.godot else (str(DEFAULT_GODOT) if DEFAULT_GODOT.exists() else "godot")
    res_rel = ".playtest/competition/%s/replays" % args.name
    procs = []
    t0 = time.time()
    run_tag = time.strftime("r%H%M%S")
    for wi, shard in enumerate(shards):
        jp = jobs_dir / f"{run_tag}_{wi:02d}.json"
        jp.write_text(json.dumps(shard, ensure_ascii=False), encoding="utf-8")
        outp = logs_dir / f"{run_tag}_{wi:02d}.jsonl"
        if outp.exists():
            outp.unlink()
        log_out = open(logs_dir / f"{run_tag}_{wi:02d}.out.txt", "w", encoding="utf-8", errors="replace")
        log_err = open(logs_dir / f"{run_tag}_{wi:02d}.err.txt", "w", encoding="utf-8", errors="replace")
        rel_jobs = jp.relative_to(ROOT).as_posix()
        rel_out = outp.relative_to(ROOT).as_posix()
        cmd = [godot, "--headless", "--path", ".", "-s", "res://scripts/arena_comp.gd", "--",
               f"--jobs={rel_jobs}", f"--out={rel_out}", f"--save={args.save}", f"--replays={res_rel}"]
        p = subprocess.Popen(cmd, cwd=str(ROOT), stdout=log_out, stderr=log_err)
        procs.append({"p": p, "out": outp, "name": f"{run_tag}_{wi:02d}", "log_out": log_out, "log_err": log_err})
    deadline = time.time() + float(args.timeout)
    last_report = 0.0
    while procs and any(pr["p"].poll() is None for pr in procs):
        if time.time() > deadline:
            for pr in procs:
                if pr["p"].poll() is None:
                    pr["p"].kill()
            log("[comp] TIMEOUT -> killed remaining workers")
            break
        done = 0
        for pr in procs:
            if pr["out"].exists():
                done += len(pr["out"].read_text(encoding="utf-8", errors="replace").splitlines())
        if time.time() - last_report > 20:
            last_report = time.time()
            log(f"[comp] {len(existing) + done}/{len(jobs)} done  ({time.time() - t0:.1f}s)")
        time.sleep(0.5)
    for pr in procs:
        pr["log_out"].close()
        pr["log_err"].close()
    rows: dict[str, dict] = dict(existing)
    for f in sorted(logs_dir.glob("*.jsonl")):
        for line in f.read_text(encoding="utf-8", errors="replace").splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                log(f"[comp] bad jsonl line in {f.name}")
                continue
            rows[row.get("id", "")] = row
    ordered = [rows.get(j["id"]) for j in jobs if j["id"] in rows]
    (outdir / "results.jsonl").write_text(
        "\n".join(json.dumps(r, ensure_ascii=False) for r in ordered) + "\n", encoding="utf-8")
    for f in sorted(logs_dir.glob(f"{run_tag}_*.err.txt")):
        txt = f.read_text(encoding="utf-8", errors="replace").strip()
        if txt:
            log(f"[comp] {f.name} stderr non-empty:\n" + "\n".join(txt.splitlines()[:6]))
    log(f"[comp] merged {len(ordered)}/{len(jobs)} results in {time.time() - t0:.1f}s")
    summarize(args.name, quiet=True, logf=logf)
    logf.close()
    return 0 if len(ordered) == len(jobs) else 3


def _load(name: str) -> list[dict]:
    p = COMP_DIR / name / "results.jsonl"
    rows = []
    for line in p.read_text(encoding="utf-8").splitlines():
        if line.strip():
            rows.append(json.loads(line))
    return rows


def _is_actual(row: dict) -> bool:
    return "error" not in row


def summarize(name: str, quiet: bool = False, logf=None) -> dict:
    rows = [r for r in _load(name) if _is_actual(r)]
    outdir = COMP_DIR / name
    hunters = sorted({r["hunter"] for r in rows}, key=lambda h: HUNTERS.index(h) if h in HUNTERS else 99)
    seeds = sorted({r["seed"] for r in rows})
    traits = sorted({r.get("hunter_trait", "blink") for r in rows})
    diffs = sorted({r.get("difficulty", "hard") for r in rows})
    lines: list[str] = []
    W = lines.append
    W(f"# 陪練結果摘要｜{name}\n")
    W(f"- 場數：{len(rows)}｜裁決者：{', '.join(SHORT.get(h, h) for h in hunters)}｜種子：{seeds}｜特質：{traits}｜難度：{diffs}")
    if rows:
        W(f"- 平均時長：{statistics.mean(r['time'] for r in rows):.1f}s｜平均 ReplayIO 異常：{statistics.mean(r['anom_total'] for r in rows):.2f}/場｜總牆鐘 {sum(r['wall_ms'] for r in rows) / 1000.0:.0f}s")
    summary: dict = {"name": name, "n": len(rows), "seeds": seeds, "hunters": {}}

    def verdict(r: dict) -> str:
        res = r.get("result")
        if res == "regulator":
            return "R"
        if res == "survivor":
            return "S"
        return "T"

    W("\n## 1. 裁決者總覽（依對局結果）\n")
    W("| 裁決者 | 場 | 裁決勝 | 破陣勝 | 平/超時 | 平均時長 | 均封機 | 均撤離 | 均封逐 | 均命中 | 均掛椅 | 均救援 | 均異常 |")
    W("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for hid in hunters:
        hr = [r for r in rows if r["hunter"] == hid]
        v = Counter(verdict(r) for r in hr)
        summary["hunters"][hid] = {
            "n": len(hr), "R": v.get("R", 0), "S": v.get("S", 0), "T": v.get("T", 0),
            "avg_time": round(statistics.mean(r["time"] for r in hr), 1) if hr else 0,
            "anoms": dict(Counter(c for r in hr for c in r.get("anom_counts", {}))),
        }
        W("| {} | {} | {} | {} | {} | {:.1f}s | {:.2f} | {:.2f} | {:.2f} | {:.2f} | {:.2f} | {:.2f} | {:.2f} |".format(
            SHORT.get(hid, hid), len(hr), v.get("R", 0), v.get("S", 0), v.get("T", 0),
            statistics.mean(r["time"] for r in hr), statistics.mean(r["machines_done"] for r in hr),
            statistics.mean(r["escaped"] for r in hr), statistics.mean(r["eliminated"] for r in hr),
            statistics.mean(r["hits"] for r in hr), statistics.mean(r["chairs"] for r in hr),
            statistics.mean(r["rescues"] for r in hr), statistics.mean(r["anom_total"] for r in hr)))

    W("\n## 2. 裁決者 × 出戰陣容（BO1 禁 2 人後 4 人出戰；每格 = 裁決勝-破陣勝-平）\n")
    squads = all_squads()
    sq_win: dict = {hid: {} for hid in hunters}
    W("| 裁決者 | " + " | ".join(squad_key(s) for s in squads) + " | 合計 |")
    W("|---|" + "---|" * (len(squads) + 1))
    for hid in hunters:
        hr = [r for r in rows if r["hunter"] == hid]
        cells = []
        tr = ts = tt = 0
        for sq in squads:
            sr = [r for r in hr if r["survivors"] == sq]
            v = Counter(verdict(r) for r in sr)
            r_, s_, t_ = v.get("R", 0), v.get("S", 0), v.get("T", 0)
            tr += r_; ts += s_; tt += t_
            cells.append(f"{r_}-{s_}-{t_}" if sr else "·")
            sq_win[hid][squad_id(sq)] = {"squad": sq, "label": squad_key(sq), "R": r_, "S": s_, "T": t_,
                                        "n": len(sr),
                                        "avg_time": round(statistics.mean(x["time"] for x in sr), 1) if sr else 0,
                                        "avg_anom": round(statistics.mean(x["anom_total"] for x in sr), 2) if sr else 0}
        cells.append(f"{tr}-{ts}-{tt}")
        W("| " + SHORT.get(hid, hid) + " | " + " | ".join(cells) + " |")
    summary["squads"] = sq_win

    W("\n## 3. 破陣者角色（在場時隊伍勝率）\n")
    W("| 角色 | 場 | 破陣勝 | 裁決勝 | 平 | 破陣勝率 | 平均存活(4-封逐) |")
    W("|---|---|---|---|---|---|---|")
    role_stats = {}
    for sid in SURV_POOL:
        rr = [r for r in rows if sid in r["survivors"]]
        if not rr:
            continue
        v = Counter(verdict(r) for r in rr)
        role_stats[sid] = {"n": len(rr), "S": v.get("S", 0), "R": v.get("R", 0), "T": v.get("T", 0)}
        W(f"| {SHORT.get(sid, sid)} | {len(rr)} | {v.get('S', 0)} | {v.get('R', 0)} | {v.get('T', 0)} | {v.get('S', 0) / len(rr) * 100:.1f}% | {statistics.mean(4 - r['eliminated'] for r in rr):.2f} |")
    summary["roles"] = role_stats

    W("\n## 4. ReplayIO 黑盒子異常統計\n")
    code_tot = Counter()
    code_crit = Counter()
    code_actor = defaultdict(Counter)
    for r in rows:
        for c, n in r.get("anom_counts", {}).items():
            code_tot[c] += n
        for a in r.get("anomalies", []):
            if a.get("sev") == "CRITICAL":
                code_crit[a["code"]] += 1
            code_actor[a["code"]][a.get("actor", "?")[0] if a.get("actor") else "?"] += 1
    W("| 代碼 | 次數 | 場均 | 有異常場數 | CRIT(前18筆) | 主要席次 |")
    W("|---|---|---|---|---|---|")
    for c, n in code_tot.most_common():
        n_games = sum(1 for r in rows if r.get("anom_counts", {}).get(c, 0) > 0)
        W(f"| {c} | {n} | {n / max(1, len(rows)):.2f} | {n_games} | {code_crit[c]} | {dict(code_actor[c].most_common(3))} |")
    summary["anom_codes"] = dict(code_tot)

    W("\n## 5. 異常最多的場次（前 10）\n")
    W("| id | 結果 | 時長 | 封機 | 撤 | 逐 | 異常 | 細項 |")
    W("|---|---|---|---|---|---|---|---|")
    worst = sorted(rows, key=lambda r: (-r["anom_total"], r["id"]))[:10]
    for r in worst:
        W(f"| {r['id']} | {r['result']} | {r['time']}s | {r['machines_done']} | {r['escaped']} | {r['eliminated']} | {r['anom_total']} | {r.get('anom_counts', {})} |")
    timeouts = [r for r in rows if r["result"] not in ("regulator", "survivor") or r["time"] >= 690]
    summary["timeouts"] = len(timeouts)
    W(f"\n- 超時/未決場數：{len(timeouts)}" + ("（" + ", ".join(r["id"] for r in timeouts[:20]) + "）" if timeouts else ""))
    summary["rows_with_anom"] = sum(1 for r in rows if r["anom_total"] > 0)

    text = "\n".join(lines) + "\n"
    (outdir / "SUMMARY.md").write_text(text, encoding="utf-8")
    (outdir / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=1), encoding="utf-8")
    if not quiet:
        print(text)
        if logf is not None:
            logf.write(text + "\n")
    return summary


def merge_cmd(args: argparse.Namespace) -> int:
    """把多個 run 的 results.jsonl 合併成一個新 run（依 id 去重、後者覆蓋前者），方便分段補跑後整合摘要。"""
    rows: dict[str, dict] = {}
    for part in [x.strip() for x in str(args.parts).split(",") if x.strip()]:
        for r in _load(part):
            rows[r.get("id", "")] = r
    outdir = COMP_DIR / args.name
    outdir.mkdir(parents=True, exist_ok=True)
    ordered = list(rows.values())
    ordered.sort(key=lambda r: (r.get("seed", 0), r.get("hunter", ""), r.get("id", "")))
    (outdir / "results.jsonl").write_text(
        "\n".join(json.dumps(r, ensure_ascii=False) for r in ordered) + "\n", encoding="utf-8")
    summarize(args.name, quiet=False)
    print(f"[comp] merged {len(ordered)} rows from {args.parts} -> {args.name}")
    return 0


def diff_cmd(args: argparse.Namespace) -> int:
    a = json.loads((COMP_DIR / args.before / "summary.json").read_text(encoding="utf-8"))
    b = json.loads((COMP_DIR / args.after / "summary.json").read_text(encoding="utf-8"))
    lines = [f"# 差異｜{args.before} → {args.after}\n",
             "| 裁決者 | 版本 | 場 | 裁決勝 | 破陣勝 | 平 | 均時 | 均異常 | 異常合計 |",
             "|---|---|---|---|---|---|---|---|---|"]
    for hid in HUNTERS:
        for lbl, s in (("before", a), ("after", b)):
            h = s["hunters"].get(hid)
            if not h:
                continue
            an = sum(h.get("anoms", {}).values())
            lines.append(f"| {SHORT.get(hid, hid)} | {lbl} ({s['name']}) | {h['n']} | {h['R']} | {h['S']} | {h['T']} | {h['avg_time']}s | {an / max(1, h['n']):.2f} | {an} |")
    lines.append("\n## 異常代碼\n")
    lines.append("| 代碼 | before | after |")
    lines.append("|---|---|---|")
    for c in sorted(set(a.get("anom_codes", {})) | set(b.get("anom_codes", {}))):
        lines.append(f"| {c} | {a.get('anom_codes', {}).get(c, 0)} | {b.get('anom_codes', {}).get(c, 0)} |")
    text = "\n".join(lines) + "\n"
    (COMP_DIR / args.after / "DIFF.md").write_text(text, encoding="utf-8")
    print(text)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run")
    r.add_argument("--name", required=True)
    r.add_argument("--seeds", default="101,102,103")
    r.add_argument("--hunters", default="wave_warden,cerberus")
    r.add_argument("--squads", default="all", choices=["all", "top4", "hunter-best"])
    r.add_argument("--only-squads", default="")
    r.add_argument("--traits", default="blink")
    r.add_argument("--difficulty", default="hard")
    r.add_argument("--workers", default="10")
    r.add_argument("--timeout", default="1500")
    r.add_argument("--save", default="auto", choices=["auto", "all", "none"])
    r.add_argument("--save-all", action="store_true")
    r.add_argument("--limit", default="0")
    r.add_argument("--godot", default="")
    r.add_argument("--resume", action="store_true")
    s = sub.add_parser("summary")
    s.add_argument("--name", required=True)
    d = sub.add_parser("diff")
    d.add_argument("--before", required=True)
    d.add_argument("--after", required=True)
    m = sub.add_parser("merge")
    m.add_argument("--name", required=True)
    m.add_argument("--parts", required=True)
    args = ap.parse_args()
    if args.cmd == "run":
        return run_cmd(args)
    if args.cmd == "summary":
        summarize(args.name)
        return 0
    if args.cmd == "merge":
        return merge_cmd(args)
    return diff_cmd(args)


if __name__ == "__main__":
    sys.exit(main())
