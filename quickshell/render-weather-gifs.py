#!/usr/bin/env python3
"""Render themed Meteocons SVGs to transparent animated GIFs.

Qt's SVG renderer does not play SMIL/CSS animations, so the Calendar
weather card uses GIF loops captured from the animated SVGs in Chromium
(omit_background screenshots stitched with ffmpeg). Run by theme-ctl in
the background after recoloring themed/*.svg; also runnable manually.

Usage: render-weather-gifs.py [slug ...]  (default: all themed/*.svg)
"""

import os
import subprocess
import sys
import tempfile

HOME = os.path.expanduser("~")
THEMED_DIR = os.path.join(HOME, ".config/quickshell/assets/weather-icons/themed")
SIZE = 256
FPS = 12
FRAMES = 36


def render_slug(page, slug, svg_path, out_gif):
    page.goto(f"file://{svg_path}")
    page.wait_for_timeout(400)
    with tempfile.TemporaryDirectory(prefix=f"wx-{slug}-") as td:
        for i in range(FRAMES):
            page.screenshot(path=os.path.join(td, f"frame_{i:03d}.png"), omit_background=True)
            page.wait_for_timeout(1000 // FPS)
        pal = os.path.join(td, "pal.png")
        pat = os.path.join(td, "frame_%03d.png")
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-framerate", str(FPS), "-i", pat,
             "-vf", "palettegen", pal],
            check=True,
        )
        tmp_gif = out_gif + ".tmp.gif"
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-framerate", str(FPS), "-i", pat, "-i", pal,
             "-filter_complex", "[0:v][1:v]paletteuse", tmp_gif],
            check=True,
        )
        os.replace(tmp_gif, out_gif)


def main():
    slugs = sys.argv[1:]
    if not slugs:
        slugs = sorted(f[:-4] for f in os.listdir(THEMED_DIR) if f.endswith(".svg"))
    from playwright.sync_api import sync_playwright

    with sync_playwright() as p:
        browser = p.chromium.launch()
        page = browser.new_page(viewport={"width": SIZE, "height": SIZE})
        for slug in slugs:
            svg = os.path.join(THEMED_DIR, slug + ".svg")
            if not os.path.exists(svg):
                print(f"skip {slug}: no themed svg", flush=True)
                continue
            out = os.path.join(THEMED_DIR, slug + ".gif")
            render_slug(page, slug, svg, out)
            print(f"{slug}.gif: {os.path.getsize(out)} bytes", flush=True)
        browser.close()


if __name__ == "__main__":
    main()
