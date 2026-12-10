#!/usr/bin/env python3
"""Scoped CAVA for the Quickshell bar: visualizes ONLY the music player's
audio stream (MPRIS allowlist like Bar.qml: spotifast/zapfast/spotify/...,
browsers and mpv/vlc excluded), not the whole system monitor.

Loop: find the Playing music player -> resolve its PipeWire sink-input node
-> run cava with source=<that node>. If the player/stream changes or stops,
kill cava and re-resolve. Fallback source=auto only when resolution fails
transiently. Stdout (bars) is inherited by cava; diagnostics go to stderr.
--dry-run: resolve once, print player/node, exit.
"""
import json
import os
import signal
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
TEMPLATE = os.path.join(HOME, ".config/quickshell/cava-bar.conf")
GEN_CONF = "/tmp/qs-cava-music.conf"
DENY = ("chrom", "ardia", "firefox", "brave", "zen", "mpv", "vlc")
ALLOW = ("spotifast", "zapfast", "spotify", "mpd", "music", "cider", "amberol", "rhythmbox")


def log(*a):
    print("[cava-music]", *a, file=sys.stderr, flush=True)


def players():
    try:
        out = subprocess.run(["playerctl", "-l"], capture_output=True, text=True, timeout=5).stdout
    except Exception:
        return []
    return [ln.strip() for ln in out.splitlines() if ln.strip()]


def status(player):
    try:
        return subprocess.run(["playerctl", "-p", player, "status"],
                              capture_output=True, text=True, timeout=5).stdout.strip()
    except Exception:
        return ""


def pick_player():
    """First Playing allowlisted player; else first allowlisted with a track."""
    cands = []
    for p in players():
        low = p.lower()
        if any(d in low for d in DENY):
            continue
        if any(a in low for a in ALLOW):
            cands.append(p)
    for p in cands:
        if status(p) == "Playing":
            return p
    return None  # cava only runs while music is actually playing (like Bar.qml)


def resolve_node(player):
    hint = player.lower().split(".")[0]
    try:
        out = subprocess.run(["pactl", "-f", "json", "list", "sink-inputs"],
                             capture_output=True, text=True, timeout=5).stdout
        inputs = json.loads(out or "[]")
    except Exception:
        return None
    for inp in inputs:
        props = inp.get("properties", {}) or {}
        cands = [str(props.get("node.name", "")).lower(),
                 str(props.get("application.name", "")).lower(),
                 str(props.get("media.name", "")).lower()]
        if any(hint in c for c in cands):
            return props.get("node.name")
    return None


def write_conf(source):
    with open(TEMPLATE) as f:
        lines = f.readlines()
    out = []
    for ln in lines:
        if ln.strip().startswith("source"):
            out.append(f"source = {source}\n")
        else:
            out.append(ln)
    with open(GEN_CONF, "w") as f:
        f.writelines(out)
    return GEN_CONF


def main():
    dry = "--dry-run" in sys.argv
    child = None
    current = None  # (player, node)

    def stop_child():
        nonlocal child
        if child and child.poll() is None:
            child.terminate()
            try:
                child.wait(timeout=2)
            except subprocess.TimeoutExpired:
                child.kill()
        child = None

    def on_term(*_a):
        stop_child()
        sys.exit(0)

    signal.signal(signal.SIGTERM, on_term)
    signal.signal(signal.SIGINT, on_term)

    while True:
        player = pick_player()
        node = resolve_node(player) if player else None
        want = (player, node) if player else None
        if dry:
            print(json.dumps({"player": player, "node": node}))
            return
        if want is None:
            stop_child()
            current = None
            time.sleep(1.0)
            continue
        if want != current:
            stop_child()
            conf = write_conf(node or "auto")
            log(f"player={player} source={node or 'auto (fallback)'}")
            child = subprocess.Popen(["cava", "-p", conf])
            current = want
        if child is None or child.poll() is not None:
            current = None
            time.sleep(0.5)
            continue
        time.sleep(1.0)


if __name__ == "__main__":
    main()
