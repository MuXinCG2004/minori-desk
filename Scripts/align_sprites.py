#!/usr/bin/env python3
"""Slice generated whole-scene sheets and stabilize their furniture anchors."""

import argparse
import statistics
import subprocess
import tempfile
from pathlib import Path

WIDTH, HEIGHT = 480, 334
LEFT, RIGHT, DESK, WINDOW = 8, 472, 326, 198

def run(*args):
    return subprocess.check_output(["magick", *map(str, args)])

def get_anchors(path):
    w, h = map(int, run("identify", "-format", "%w %h", path).split())
    alpha = run(path, "-alpha", "extract", "-depth", "8", "gray:-")

    def runs(values):
        segments = []
        start = None
        for i, value in enumerate(values):
            if value >= 160 and start is None:
                start = i
            elif value < 160 and start is not None:
                segments.append((start, i))
                start = None
        if start is not None:
            segments.append((start, len(values)))
        return segments

    desk = []
    for y in range(int(h * 0.75), h):
        for a, b in runs(alpha[y * w:(y + 1) * w]):
            if b - a > w * 0.75:
                desk.append((a, b, y))
    if not desk:
        raise ValueError(f"No contiguous desk in {path}")
    max_width = max(b - a for a, b, _ in desk)
    broad = [(a, b) for a, b, _ in desk if b - a >= max_width - 4]
    left = statistics.median(a for a, _ in broad)
    right = statistics.median(b for _, b in broad)
    shelf_bottom = max(y for _, _, y in desk)
    window = []
    for fraction in (0.205, 0.21, 0.215, 0.22, 0.225, 0.23, 0.235, 0.24):
        x = round(left + (right - left) * fraction)
        for top, bottom in runs(alpha[x::w]):
            if top < shelf_bottom * 0.36 and shelf_bottom * 0.44 < bottom < shelf_bottom * 0.71:
                window.append(bottom)
                break
    if not window:
        raise ValueError(f"No usable window bottom edge in {path}")
    return (left, right, shelf_bottom, min(window))

def place_sheet(sheet, rows, names, output):
    width, height = map(int, run("identify", "-format", "%w %h", sheet).split())
    with tempfile.TemporaryDirectory() as temporary:
        crop = Path(temporary) / "frame.png"
        for index, name in enumerate(names):
            row, column = divmod(index, 3)
            x = round(column * width / 3)
            y = round(row * height / rows)
            w = round((column + 1) * width / 3) - x
            h = round((row + 1) * height / rows) - y
            run(sheet, "-crop", f"{w}x{h}+{x}+{y}", "+repage", crop)
            left, right, desk, window = get_anchors(crop)
            sx = (RIGHT - LEFT) / (right - left)
            sy = (DESK - WINDOW) / (desk - window)
            tx = LEFT - left * sx
            ty = DESK - desk * sy
            frame = output / f"{name}.png"
            run(
                crop, "-virtual-pixel", "transparent", "-filter", "Mitchell",
                "-define", f"distort:viewport={WIDTH}x{HEIGHT}+0+0",
                "+distort", "AffineProjection", f"{sx},0,0,{sy},{tx},{ty}",
                "+repage", frame,
            )
            expected = (LEFT, RIGHT, DESK, WINDOW)
            actual = get_anchors(frame)
            if max(abs(a - b) for a, b in zip(actual, expected)) > 3:
                raise ValueError(f"{name}: anchors {actual} did not align to {expected}")
            print(f"{name}: {actual}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("wave_sheet", type=Path, help="3 × 3 full-scene sheet")
    parser.add_argument("actions_sheet", type=Path, help="3 × 2 full-scene tea and nap sheet")
    parser.add_argument("output", type=Path)
    parser.add_argument("--more-sheet", type=Path, help="3 × 3 writing, cheering, and stretching sheet")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    place_sheet(args.wave_sheet, 3, ["idle", *(f"wave-{n}" for n in range(1, 9))], args.output)
    place_sheet(args.actions_sheet, 2, [f"{action}-{n}" for action in ("tea", "nap")
                                       for n in range(1, 4)], args.output)
    if args.more_sheet:
        place_sheet(args.more_sheet, 3, [f"{action}-{n}" for action in ("write", "cheer", "stretch")
                                       for n in range(1, 4)], args.output)
