#!/usr/bin/env python3
"""Grouped process list for the MonitorPanel Task Manager.

Collapses every process under its root ancestor (the top-level app/service
launched by the user session, e.g. all `chrome` children under the main
`chrome` pid), aggregating CPU/RAM and counting members. Kernel threads
(root pid 2) are excluded.

Usage: procgroups.py [cpu|mem]
Emits up to 14 lines: pid|name|cpu_pct|ram_mb|count
"""

import subprocess
import sys
from collections import defaultdict

mode = sys.argv[1] if len(sys.argv) > 1 else "cpu"

out = subprocess.check_output(
    ["ps", "-eo", "pid=,ppid=,comm=,%cpu=,rss="], text=True, errors="ignore"
)

procs = {}
for line in out.splitlines():
    parts = line.split()
    if len(parts) < 5:
        continue
    try:
        pid = int(parts[0])
        ppid = int(parts[1])
        cpu = float(parts[-2])
        rss = int(parts[-1])
    except ValueError:
        continue
    comm = parts[2]
    procs[pid] = (ppid, comm, cpu, rss)


def root_of(pid):
    seen = set()
    cur = pid
    while cur not in seen:
        seen.add(cur)
        ppid = procs.get(cur, (0, "", 0, 0))[0]
        if ppid <= 1 or ppid not in procs:
            return cur
        pcomm = procs[ppid][1]
        if pcomm.startswith("systemd") or pcomm == "init":
            return cur
        cur = ppid
    return cur


groups = {}
for pid, (ppid, comm, cpu, rss) in procs.items():
    if pid <= 2:
        continue
    root = root_of(pid)
    if root == 2:  # kernel threads
        continue
    g = groups.setdefault(root, {"name": procs[root][1], "cpu": 0.0, "rss": 0, "count": 0})
    g["cpu"] += cpu
    g["rss"] += rss
    g["count"] += 1

key = (lambda kv: kv[1]["cpu"]) if mode == "cpu" else (lambda kv: kv[1]["rss"])
for pid, g in sorted(groups.items(), key=key, reverse=True)[:14]:
    print(f"{pid}|{g['name']}|{g['cpu']:.1f}|{g['rss'] // 1024}|{g['count']}")
