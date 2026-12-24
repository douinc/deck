#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["manifold3d==4.0.0", "numpy", "shapely>=2", "trimesh", "networkx", "scipy", "svgpathtools"]
# ///
"""Writes public/web/deck-case.json, the closed case for the landing page's 3D view.

Run by `just case-usb`. public/web/deck-case.js draws it. Each part has base64
arrays: int16 positions in 1/1000 mm, int8 normals, uint16 triangles, and int16
end points of the edges worth drawing as lines. `lift` is how far, in mm, the
part rises when the case is opened.
"""

import base64
import json

import manifold3d as m3d
import numpy as np
import trimesh

import build as c

OUT = c.HERE.parent.parent / "public" / "web" / "deck-case.json"


def tube(w, h, r, x0, x1, z):
    """Rounded bar along x, centred on y = 0, with its underside at z."""
    bar = c.prism(c.rrect(h, w, r), 0, x1 - x0)
    return bar.rotate((0, 90, 0)).translate((x0, 0, z + h / 2))


def part(solid, color, lift):
    mesh = c.to_trimesh(c.clean(solid))
    mesh.merge_vertices()
    sharp = mesh.face_adjacency_angles > np.radians(25)
    lines = mesh.vertices[mesh.face_adjacency_edges[sharp]]
    smooth = trimesh.graph.smooth_shade(mesh, angle=np.radians(25))
    assert len(smooth.vertices) < 65536 and np.abs(mesh.vertices).max() < 32.767
    pack = lambda a, scale, kind: base64.b64encode(np.round(np.asarray(a) * scale).astype(kind).tobytes()).decode()
    return {
        "color": color, "lift": lift,
        "positions": pack(smooth.vertices, 1000, "<i2"),
        "normals": pack(smooth.vertex_normals, 127, "i1"),
        "triangles": pack(smooth.faces, 1, "<u2"),
        "lines": pack(lines, 1000, "<i2"),
    }


def main():
    top = c.BOARD_TOP
    pcb = c.prism(c.rrect(c.PCB_X, c.PCB_Y, c.PCB_R), c.BOARD_Z, top)
    x0, y0, x1, y1, h = c.PARTS["radio shield"]
    shield = c.block(x0, x1, y0, y1, top, top + h)
    x0, _, x1, _, h = c.PARTS["usb"]
    shell = tube(c.USB_W, h, 1.5, x0, x1, top)
    shell -= tube(c.USB_W - 0.6, h - 0.6, 1.2, x0 + 1.5, x1 + 1, top + 0.3)
    shell += c.block(x0 + 1, x1 - 1, -3.35, 3.35, top + h / 2 - 0.35, top + h / 2 + 0.35)
    button = c.block(7.27, 9.87, 4.92, 6.52, top, top + 0.63)
    button += m3d.Manifold.cylinder(0.9, 0.5, quality=32).translate((*c.RESET, top))
    led = c.block(c.LED[0] - 0.5, c.LED[0] + 0.5, c.LED[1] - 0.5, c.LED[1] + 0.5, top, top + 0.3)
    rim = c.prism(c.border(), c.TOTAL - c.INLAY, c.TOTAL)
    x0, y0, x1, y1 = c.footprint().bounds
    # Round the size itself, so the page shows what build.py prints
    low = [round(x0, 2), round(y0, 2)]
    high = [round(low[0] + round(x1 - x0, 2), 2), round(low[1] + round(y1 - y0, 2), 2)]
    model = {
        "min": [*low, 0], "max": [*high, round(c.TOTAL, 2)],
        "parts": [
            part(c.build_base(), "#ffffff", 0),
            part(c.base_borders(), "#2563eb", 0),
            part(c.prism(c.dou_mark(), 0, c.INLAY), "#1e77e0", 0),
            part(pcb, "#26282c", 7),
            part(shield + shell + button, "#c3c7cc", 7),
            part(led, "#5fe39a", 7),
            part(c.build_lid(), "#ffffff", 16),
            part(rim, "#2563eb", 16),
        ],
    }
    OUT.write_text(json.dumps(model, separators=(",", ":")) + "\n")
    print(f"{OUT.name}: {OUT.stat().st_size / 1000:.0f} kB")


if __name__ == "__main__":
    main()
