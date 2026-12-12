#!/usr/bin/env python3
"""Generate pcb-parts.scad: the space each component takes up on the PCB.

Exports every footprint's 3D model from KiCad (kicad-cli, one part at a
time) and records the bounding box of the part above the top surface and
below the bottom surface separately.  pcb.scad turns these into blocks for
the negative mould.

Run from anywhere after the PCB layout changes:
    python3 stl/gen-pcb-parts.py
"""
import os
import re
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
PCB_DIR = os.path.join(HERE, "..", "pcb")
PCB = os.path.join(PCB_DIR, "rainbow-music-pegasus.kicad_pcb")
OUT = os.path.join(HERE, "pcb-parts.scad")
KICAD_CLI = os.environ.get(
    "KICAD_CLI", "/Applications/KiCad/KiCad.app/Contents/MacOS/kicad-cli")
MODELS = os.environ.get(
    "KICAD_3DMODELS", "/Applications/KiCad/KiCad.app/Contents/SharedSupport/3dmodels")

# KiCad's STL export makes the board body 1.51 mm and lifts top parts onto
# 1.59 mm (pads/mask), and drops bottom parts to -0.09 mm.  Map those
# surfaces onto a real 1.6 mm board whose bottom is z = 0.
KI_BODY = 1.51
KI_TOP = 1.59
KI_BOT = -0.09
EPS = 1e-3

# Parts drawn by hand in pcb.scad (the mic sits in a notch, through the board).
SKIP = {"MK1"}


def read_text(path):
    with open(path) as f:
        return f.read()


def board_origin(pcb):
    """Bottom-left corner of the Edge.Cuts outline, in KiCad coordinates."""
    xs, ys = [], []
    for m in re.finditer(r"\(gr_(?:line|arc)\s*\(start ([-\d.]+) ([-\d.]+)\).*?"
                         r"\(end ([-\d.]+) ([-\d.]+)\)(.*?)\(layer \"([^\"]+)\"\)",
                         pcb, re.S):
        if m.group(6) != "Edge.Cuts":
            continue
        xs += [float(m.group(1)), float(m.group(3))]
        ys += [float(m.group(2)), float(m.group(4))]
    return min(xs), max(ys)


def references(pcb):
    refs = re.findall(r'\(property "Reference" "([A-Z]+[0-9]+)"', pcb)
    return sorted(set(refs), key=lambda r: (re.sub(r"\d", "", r), int(re.sub(r"\D", "", r))))


def triangles(path):
    with open(path, "rb") as f:
        data = f.read()
    if data[:5] == b"solid":
        cur = []
        for line in data.decode(errors="ignore").splitlines():
            t = line.split()
            if t and t[0] == "vertex":
                cur.append(tuple(map(float, t[1:4])))
                if len(cur) == 3:
                    yield cur
                    cur = []
    else:
        n = struct.unpack("<I", data[80:84])[0]
        for i in range(n):
            v = struct.unpack("<12f", data[84 + i * 50:84 + i * 50 + 48])
            yield [v[3:6], v[6:9], v[9:12]]


def is_board(tri, width, length):
    """Faces of the bare board body (flat at z = 0 or 1.51, inside the outline)."""
    return all((abs(z) < EPS or abs(z - KI_BODY) < EPS)
               and -EPS <= x <= width + EPS and -EPS <= y <= length + EPS
               for x, y, z in tri)


def bbox(points):
    if not points:
        return None
    return [min(p[0] for p in points), max(p[0] for p in points),
            min(p[1] for p in points), max(p[1] for p in points),
            min(p[2] for p in points), max(p[2] for p in points)]


def export(ref, ox, oy, out, extra):
    cmd = [KICAD_CLI, "pcb", "export", "stl", *extra,
           "--user-origin", f"{ox}x{oy}mm", "-f", "-o", out, PCB]
    if ref:
        cmd[4:4] = ["--component-filter", ref]
    else:
        cmd[4:4] = ["--board-only"]
    return subprocess.run(cmd, capture_output=True, text=True).returncode == 0


def main():
    pcb = read_text(PCB)
    ox, oy = board_origin(pcb)
    defs = ["-D", f"KICAD10_3DMODEL_DIR={MODELS}",
            "-D", f"KICAD_PROJECT={os.path.abspath(PCB_DIR)}",
            "-D", f"KIPRJMOD={os.path.abspath(PCB_DIR)}"]
    top, bottom = [], []
    with tempfile.TemporaryDirectory() as tmp:
        board = os.path.join(tmp, "board.stl")
        if not export(None, ox, oy, board, defs):
            sys.exit("kicad-cli could not export the board")
        b = bbox([p for t in triangles(board) for p in t])
        width, length = b[1], b[3]
        for ref in references(pcb):
            if ref in SKIP:
                continue
            path = os.path.join(tmp, ref + ".stl")
            if not export(ref, ox, oy, path, defs):
                continue   # no 3D model
            pts = [p for t in triangles(path) if not is_board(t, width, length) for p in t]
            up = bbox([p for p in pts if p[2] > KI_TOP - EPS])
            dn = bbox([p for p in pts if p[2] < KI_BOT + EPS])
            if up and up[5] - KI_TOP > 0.05:
                top.append((ref, up[0], up[1], up[2], up[3], up[5] - KI_TOP))
            if dn and KI_BOT - dn[4] > 0.05:
                bottom.append((ref, dn[0], dn[1], dn[2], dn[3], KI_BOT - dn[4]))
            print(ref, file=sys.stderr)

    def rows(parts):
        return "\n".join(
            f'    ["{r}", {x0:8.3f}, {x1:8.3f}, {y0:7.3f}, {y1:7.3f}, {h:6.3f}],'
            for r, x0, x1, y0, y1, h in parts)

    with open(OUT, "w") as f:
        f.write(f"""// Generated by gen-pcb-parts.py from pcb/rainbow-music-pegasus.kicad_pcb.
// Do not edit by hand: re-run the script after the layout changes.
//
// Board frame: origin at the board's bottom-left corner, x along the LED
// strip, y across it, z = 0 on the bottom face.  Each row is
//   [ref, x_min, x_max, y_min, y_max, height]
// where height is how far the part stands off that face (mm).
// Test points, solder jumpers and the logo have no height and no row.

// Above the top face (z = pcb_h)
pcb_parts_top = [
{rows(top)}
];

// Below the bottom face (z = 0), including through-hole pins and pegs
pcb_parts_bottom = [
{rows(bottom)}
];
""")
    print(f"wrote {OUT}: {len(top)} top, {len(bottom)} bottom", file=sys.stderr)


if __name__ == "__main__":
    main()
