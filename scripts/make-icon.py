#!/usr/bin/env python3
"""Draws the app icon's layers and writes CacheHugger/AppIcon.icon (Icon Composer format),
then exports docs/icon.png for the README with Xcode's icon tool.

The creature is original artwork: smooth centre lines that are given a varying thickness.
Usage: python3 scripts/make-icon.py
"""
import json
import math
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ICON = ROOT / "CacheHugger" / "AppIcon.icon"
CENTER = 512


def spline(points, steps=14):
    """Catmull-Rom curve through (x, y, radius) points."""
    padded = [points[0], *points, points[-1]]
    result = []
    for a, b, c, d in zip(padded, padded[1:], padded[2:], padded[3:]):
        for step in range(steps):
            t = step / steps
            result.append(tuple(
                0.5 * (2 * q + (r - p) * t + (2 * p - 5 * q + 4 * r - s) * t**2 + (3 * q - p - 3 * r + s) * t**3)
                for p, q, r, s in zip(a, b, c, d)))
    return [*result, points[-1]]


def limb(points):
    """Outline of a limb whose thickness follows the points' radii, with a round tip."""
    line = spline(points)
    left, right = [], []
    for i, (x, y, r) in enumerate(line):
        x0, y0, _ = line[max(i - 1, 0)]
        x1, y1, _ = line[min(i + 1, len(line) - 1)]
        length = math.hypot(x1 - x0, y1 - y0) or 1
        nx, ny = (y0 - y1) / length, (x1 - x0) / length
        left.append((x + nx * r, y + ny * r))
        right.append((x - nx * r, y - ny * r))
    x, y, r = line[-1]
    start = math.atan2(left[-1][1] - y, left[-1][0] - x)
    tip = [(x + r * math.cos(start - math.pi * i / 8), y + r * math.sin(start - math.pi * i / 8)) for i in range(1, 8)]
    outline = left + tip + right[::-1]
    return "M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in outline) + "Z"


def mirrored(points):
    return [(2 * CENTER - x, y, r) for x, y, r in points]


def svg(*paths):
    body = "".join(f'<path d="{path}"/>' for path in paths)
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{body}</svg>\n'


# Right-hand fingers from front to back: root, then bone (thin) and knuckle (thick) in turn, tip.
FINGERS = [
    [(538, 330, 26), (562, 262, 19), (604, 196, 32), (598, 142, 19), (566, 104, 25), (526, 100, 12)],
    [(566, 356, 26), (652, 298, 19), (744, 236, 33), (764, 172, 19), (744, 118, 25), (704, 98, 12)],
    [(580, 408, 26), (692, 398, 19), (812, 372, 33), (868, 322, 19), (884, 262, 25), (858, 218, 12)],
    [(572, 466, 26), (672, 506, 19), (786, 560, 33), (858, 558, 19), (908, 518, 25), (912, 466, 12)],
]
TAIL = [(512, 560, 46), (508, 640, 40), (476, 716, 37), (404, 764, 34), (330, 790, 31), (292, 850, 28),
        (340, 910, 25), (440, 922, 22), (548, 900, 19), (640, 860, 16), (712, 800, 12), (742, 736, 6)]
SAC = [(566, 470, 30), (604, 528, 54), (606, 600, 56), (572, 654, 28)]
SPINE = [(512, 262, 5), (512, 310, 15), (512, 350, 10), (512, 392, 17), (512, 434, 11), (512, 476, 17),
         (512, 518, 11), (512, 556, 14), (512, 592, 5)]

BODY = ("M512 226C566 226 606 282 612 360C618 440 590 540 556 596C536 628 488 628 468 596"
        "C434 540 406 440 412 360C418 282 458 226 512 226Z")


def color(red, green, blue):
    return f"srgb:{red / 255:.5f},{green / 255:.5f},{blue / 255:.5f},1.00000"


def layer(name, file, fill, glass=True, opacity=None):
    result = {"name": name, "image-name": file, "glass": glass, "fill": {"solid": fill}}
    if opacity is not None:
        result["opacity"] = opacity
    return result


def group(name, layers, shadow, translucency=None):
    return {"name": name, "layers": layers, "shadow": {"kind": "neutral", "opacity": shadow}, "specular": True,
            "translucency": {"enabled": translucency is not None, "value": translucency or 0}}


def main():
    assets = ICON / "Assets"
    assets.mkdir(parents=True, exist_ok=True)
    (assets / "fingers.svg").write_text(svg(*(limb(f) for finger in FINGERS for f in (finger, mirrored(finger)))))
    (assets / "tail.svg").write_text(svg(limb(TAIL)))
    (assets / "sacs.svg").write_text(svg(limb(SAC), limb(mirrored(SAC))))
    (assets / "body.svg").write_text(svg(BODY))
    (assets / "spine.svg").write_text(svg(limb(SPINE)))

    black, soft = color(12, 10, 9), color(24, 20, 17)
    orange = {
        "linear-gradient": [color(255, 186, 26), color(196, 82, 0)],
        "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}},
    }
    document = {
        # Without a fill of its own, the Dark style gets a black background that hides the creature.
        "fill-specializations": [{"value": orange}, {"appearance": "dark", "value": orange}],
        # Front to back.
        "groups": [
            group("Back", [layer("Spine", "spine.svg", color(62, 52, 44))], 0.5),
            group("Body", [layer("Body", "body.svg", black), layer("Sacs", "sacs.svg", color(34, 28, 24))], 0.6),
            group("Limbs", [layer("Fingers", "fingers.svg", soft), layer("Tail", "tail.svg", soft)], 0.5),
        ],
        "supported-platforms": {"squares": ["macOS"]},
    }
    (ICON / "icon.json").write_text(json.dumps(document, indent=2) + "\n")
    export_preview()


def export_preview():
    developer = subprocess.run(["xcode-select", "-p"], capture_output=True, text=True, check=True).stdout.strip()
    tool = Path(developer).parent / "Applications/Icon Composer.app/Contents/Executables/ictool"
    (ROOT / "docs").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        rendered = Path(folder) / "icon.png"
        subprocess.run([tool, ICON, "--export-image", "--output-file", rendered, "--platform", "macOS",
                        "--rendition", "Default", "--width", "256", "--height", "256", "--scale", "1"], check=True)
        # ictool writes 16-bit Display P3, which some Markdown viewers do not show; 8-bit sRGB works everywhere.
        subprocess.run(["sips", "--matchTo", "/System/Library/ColorSync/Profiles/sRGB Profile.icc", rendered,
                        "--out", ROOT / "docs" / "icon.png"], check=True, capture_output=True)


if __name__ == "__main__":
    main()
