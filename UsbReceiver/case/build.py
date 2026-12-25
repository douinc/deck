#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["manifold3d==4.0.0", "numpy", "shapely>=2", "trimesh", "networkx", "scipy", "svgpathtools"]
# ///
"""Deck USB receiver case for the Seeed XIAO nRF52840 (Sense), shaped like the Deck logo.

Three fanned cards, each lower than the one in front. The front card is the case:
a base and a snap-on lid around the board. The two behind are part of the base.

Run `just case-usb`. Writes the STLs and the 3MF next to this file;
render.py makes preview.png from them.

Everything is in millimetres. x runs towards the USB-C connector, y to its left
seen from above, z up. The origin is the centre of the board, on the outside of
the case's floor. Board measurements come from Seeed's KiCad project and STEP
model (links in wiki/USB-Receiver.md); no other case was used as a source.
"""

import zipfile
from functools import lru_cache
from pathlib import Path

import manifold3d as m3d
import numpy as np
import trimesh
from shapely import affinity
from shapely.geometry import Polygon, box
from shapely.geometry.polygon import orient
from shapely.ops import polylabel, unary_union
from svgpathtools import svg2paths

HERE = Path(__file__).resolve().parent
DOU = HERE / "dou-lettermark.svg"

# ---- Board, measured ----
PCB_X, PCB_Y, PCB_R = 20.955, 17.78, 1.905
PCB_T = 1.25          # including the pads underneath
USB_W, USB_H = 8.94, 3.21  # connector width; height above the board's top face
USB_OUT = 1.53        # how far the connector sticks out past the board edge
RESET = (8.57, 5.72)
LED = (7.68, -5.72)
PARTS = {             # tallest parts near the lid: x0, y0, x1, y1, height
    "usb": (4.70, -4.47, 12.01, 4.47, USB_H),
    "radio shield": (-7.06, -5.30, 3.55, 6.30, 2.00),
    "microphone": (-10.26, -6.34, -7.61, -2.84, 0.94),
    "antenna": (-10.20, 0.21, -8.60, 3.41, 0.50),
    "reset button": (7.17, 4.42, 9.97, 7.02, 1.60),  # height with some margin
}

# ---- Case ----
GAP = 0.25            # board to wall
WALL = 1.6
FLOOR = 1.2
ROOF = 1.2
STANDOFF = 0.8        # air under the board
USB_GAP = 0.3
CHAMFER = 0.6
FIT = 0.15            # lid lip to wall
LIP = 0.9             # lid lip thickness
LIP_DEPTH = 1.2
CLIP_X = 5.0          # each clip is 10 mm long
CLIP_DOWN = 0.15      # clip end to board
BUMP, BUMP_H = 0.35, 0.9
CARD_W = 32.0         # width of each card; the board only needs 21.5
CARDS = {             # behind the front card: turn in degrees, shift back, height
    "middle": (-27, 8.0, 4.8),
    "back": (17, 15.0, 2.4),
}
BLEND = 4.0           # radius that rounds the notch where two cards meet
BORDER_IN, BORDER_W = 0.9, 1.5  # blue outline: distance from the card's edge, width
LOOP_MARGIN, LOOP_R = 0.8, 1.4  # triangular holes: plastic left around them, corner radius
DOU_W = 22.0          # width of the DOU mark underneath
INLAY = 0.4           # depth of all colored parts: two 0.2 mm layers
LED_SKIN = 0.4        # plastic left over the LED: it glows through

BOARD_Z = FLOOR + STANDOFF
BOARD_TOP = BOARD_Z + PCB_T
SEAM = BOARD_TOP + USB_H + USB_GAP
TOTAL = SEAM + ROOF
IN_X, IN_Y, IN_R = PCB_X + 2 * GAP, PCB_Y + 2 * GAP, PCB_R + GAP
OUT_X, OUT_Y, OUT_R = IN_X + 2 * WALL, CARD_W, IN_R + WALL
EPS = 0.01


def rrect(w, h, r):
    return box(-w / 2 + r, -h / 2 + r, w / 2 - r, h / 2 - r).buffer(r, quad_segs=24)


def prism(shape, z0, z1):
    polys = []
    for p in getattr(shape, "geoms", [shape]):
        p = orient(p)  # outlines counter-clockwise, holes clockwise
        polys += [list(ring.coords)[:-1] for ring in (p.exterior, *p.interiors)]
    cs = m3d.CrossSection(polys)
    return m3d.Manifold.extrude(cs, z1 - z0).translate((0, 0, z0))


def block(x0, x1, y0, y1, z0, z1):
    return m3d.Manifold.cube((x1 - x0, y1 - y0, z1 - z0)).translate((x0, y0, z0))


def outline(card="front"):
    shape = rrect(OUT_X, OUT_Y, OUT_R)
    if card == "front":
        return shape
    turn, back, _ = CARDS[card]
    return affinity.translate(affinity.rotate(shape, turn, origin=(0, 0)), -back, 0)


@lru_cache
def step(card):
    """Outline of the solid under `card`: it and every card in front, notches rounded."""
    if card == "front":
        return outline()
    upper = step("front" if card == "middle" else "middle")
    both = upper.union(outline(card))
    # Add only the rounded corners, so shared walls stay exactly in line
    filled = both.buffer(BLEND, quad_segs=48).buffer(-BLEND, quad_segs=48)
    webs = [w.buffer(0.002) for w in getattr(filled.difference(both), "geoms", []) if w.area > 0.02]
    return unary_union([both, *webs]).simplify(0.003)


def footprint():
    return step("back")


def rear_step(card):
    """step(card) as a solid with both edges chamfered.

    Every corner of the outline is an arc wider than the chamfer, so the inner
    outline has a point for each outer one and the two can be joined directly.
    """
    ring = [np.array(step(card).exterior.coords[0])]
    for point in np.array(orient(step(card)).exterior.coords)[:-1]:
        if np.linalg.norm(point - ring[-1]) > 0.02 and np.linalg.norm(point - ring[0]) > 0.02:
            ring.append(point)
    outer = np.array(ring)
    ahead = np.roll(outer, -1, axis=0) - outer
    ahead /= np.linalg.norm(ahead, axis=1, keepdims=True)
    behind = np.roll(ahead, 1, axis=0)
    left = lambda v: np.stack([-v[:, 1], v[:, 0]], axis=1)
    miter = left(ahead) + left(behind)
    inner = outer + CHAMFER * miter / (1 + (ahead * behind).sum(axis=1, keepdims=True))
    top, n = CARDS[card][2], len(outer)
    layers = [(inner, 0), (outer, CHAMFER), (outer, top - CHAMFER), (inner, top)]
    points = np.concatenate([np.column_stack([xy, np.full(n, z)]) for xy, z in layers])
    cap = np.asarray(m3d.triangulate([inner]))
    faces = [cap[:, ::-1], cap + 3 * n]
    i, j = np.arange(n), (np.arange(n) + 1) % n
    for k in range(3):
        a, b = k * n, (k + 1) * n
        faces += [np.column_stack([a + i, a + j, b + j]), np.column_stack([a + i, b + j, b + i])]
    solid = m3d.Manifold(m3d.Mesh64(points, np.concatenate(faces).astype(np.uint64)))
    assert solid.status() == m3d.Error.NoError and solid.volume() > 0, solid.status()
    return solid


def border(card="front"):
    """The blue outline of a card. It runs under the card in front."""
    shape = step(card)
    ring = shape.buffer(-BORDER_IN).difference(shape.buffer(-BORDER_IN - BORDER_W))
    if card == "front":
        return ring
    upper = step("front" if card == "middle" else "middle")
    # Fill white slivers under 0.8 mm wide between the outline and the card in front
    field = shape.buffer(-BORDER_IN - BORDER_W).difference(upper)
    thin = field.difference(field.buffer(-0.4).buffer(0.41))
    slivers = [f.buffer(0.02).intersection(field.buffer(0.01))
               for f in getattr(thin, "geoms", [thin]) if f.area > 0.1]
    ring = unary_union([ring, *slivers]).difference(upper)
    parts = [p for p in getattr(ring, "geoms", [ring]) if p.area > 0.3]
    return unary_union(parts).simplify(0.01)


def card_hole(card):
    """The triangle a rear card shows inside its blue outline. The back one takes a carabiner."""
    front = step("middle") if card == "back" else outline()
    field = step(card).buffer(-BORDER_IN - BORDER_W).difference(front)
    field = max(getattr(field, "geoms", [field]), key=lambda f: f.area)
    return field.buffer(-LOOP_MARGIN - LOOP_R).buffer(LOOP_R, quad_segs=24).simplify(0.005)


def base_borders():
    return m3d.Manifold.batch_boolean(
        [prism(border(c), CARDS[c][2] - INLAY, CARDS[c][2]) for c in CARDS], m3d.OpType.Add)


def dou_mark():
    """The DOU lettermark, centered under the front card, readable from below."""
    paths, attributes = svg2paths(str(DOU))
    shape = Polygon()
    for path, attribute in zip(paths, attributes):
        if "d" not in attribute:  # the clip rectangle
            continue
        letter = Polygon()
        for ring in path.continuous_subpaths():  # bowls are holes
            points = [ring.point(t) for t in np.linspace(0, 1, 400, endpoint=False)]
            letter = letter.symmetric_difference(Polygon([(p.real, p.imag) for p in points]).buffer(0))
        shape = shape.union(letter)
    x0, y0, x1, y1 = shape.bounds
    k = DOU_W / (x1 - x0)
    # Seen from below with USB-C at the bottom, right is -y and down is +x
    return affinity.affine_transform(
        shape, [0, k, -k, 0, -k * (y0 + y1) / 2, k * (x0 + x1) / 2]).simplify(0.01)


def chamfered(z_flat, z_edge, z_far):
    """Outer body between z_flat and z_far, with its z_flat edge chamfered."""
    full = rrect(OUT_X, OUT_Y, OUT_R)
    lo, hi = sorted((z_edge, z_far))
    small = full.buffer(-CHAMFER)
    s0, s1 = sorted((z_flat, z_flat + (EPS if z_edge > z_flat else -EPS)))
    rim = prism(full, *sorted((z_edge, z_edge + (EPS if z_far > z_edge else -EPS))))
    return m3d.Manifold.batch_hull([prism(small, s0, s1), rim]) + prism(full, lo, hi)


def bump(side, grow=0.0):
    """Triangular ridge on a clip; with `grow`, the groove that takes it."""
    wall_y = IN_Y / 2 - FIT
    z = BOARD_TOP + CLIP_DOWN + BUMP_H / 2 + 0.15
    half = BUMP_H / 2 + grow
    length = 2 * (CLIP_X - 0.5 + grow)
    tip = wall_y + BUMP + grow
    tri = m3d.CrossSection([[(wall_y - 0.3, z - half), (wall_y, z - half),
                             (tip, z - 0.1), (tip, z + 0.1),
                             (wall_y, z + half), (wall_y - 0.3, z + half)]])
    # The section is drawn in (y, z); turn it so it extrudes along x.
    solid = tri.extrude(length).rotate((90, 0, 90)).translate((-length / 2, 0, 0))
    return solid if side > 0 else solid.mirror((0, 1, 0))


def build_base():
    body = chamfered(0, CHAMFER, SEAM)
    for card in CARDS:
        body += rear_step(card)
    body -= prism(rrect(IN_X, IN_Y, IN_R), FLOOR, SEAM + 1)
    # Ledges under the board's long edges
    cavity = prism(rrect(IN_X + EPS, IN_Y + EPS, IN_R), FLOOR - EPS, BOARD_Z)
    for s in (1, -1):
        y0, y1 = sorted((s * (IN_Y / 2 - 1.2), s * (IN_Y / 2 + 0.1)))
        body += block(-10, 10, y0, y1, FLOOR - EPS, BOARD_Z) ^ cavity
        body -= bump(s, grow=0.1)
    # USB-C opening, open at the top so the board drops straight in
    w = USB_W / 2 + USB_GAP
    body -= block(IN_X / 2 - 0.5, OUT_X / 2 + 1, -w, w, BOARD_TOP - USB_GAP, SEAM + 1)
    # Slot at the back, above the middle card, for a fingernail
    body -= block(-OUT_X / 2 - 1, -OUT_X / 2 + 0.8, -4, 4, SEAM - 0.8, SEAM + 1)
    for card in CARDS:
        body -= prism(card_hole(card), -1, SEAM)
    return body - base_borders() - prism(dou_mark(), -1, INLAY)


def led_window():
    """Where the lid is thin, over the status LED: one more tilted card."""
    return affinity.translate(affinity.rotate(rrect(3.4, 2.4, 0.6), 95), *LED)


def build_lid():
    body = chamfered(TOTAL, TOTAL - CHAMFER, SEAM)
    outer = rrect(IN_X - 2 * FIT, IN_Y - 2 * FIT, IN_R - FIT)
    ring = prism(outer.difference(outer.buffer(-LIP)), SEAM - LIP_DEPTH, SEAM + EPS)
    w = USB_W / 2 + USB_GAP
    ring -= block(0, OUT_X, -w - 0.2, w + 0.2, 0, SEAM)
    body += ring
    y = IN_Y / 2 - FIT
    for s in (1, -1):
        y0, y1 = sorted((s * y, s * (y - LIP)))
        body += block(-CLIP_X, CLIP_X, y0, y1, BOARD_TOP + CLIP_DOWN, SEAM + EPS)
        body += bump(s)
    body -= prism(led_window(), SEAM - 1, TOTAL - LED_SKIN)
    return body - prism(border(), TOTAL - INLAY, TOTAL + 1)


def clean(solid):
    """Round to float32, as STL stores it, so the exported mesh is the checked one."""
    mesh = solid.to_mesh()
    out = m3d.Manifold(m3d.Mesh(np.asarray(mesh.vert_properties, np.float32)[:, :3],
                                np.asarray(mesh.tri_verts, np.uint32)))
    assert out.status() == m3d.Error.NoError, out.status()
    return out


def to_trimesh(solid):
    mesh = solid.to_mesh()
    return trimesh.Trimesh(mesh.vert_properties[:, :3], mesh.tri_verts, process=False)


def check(base, lid, inlays):
    def overlap(a, b):
        return (a ^ b).volume()

    board = prism(rrect(PCB_X, PCB_Y, PCB_R), BOARD_Z, BOARD_TOP)
    for x0, y0, x1, y1, h in PARTS.values():
        board += block(x0, x1, y0, y1, BOARD_TOP, BOARD_TOP + h)
    for name, solid in {"base": base, "lid": lid}.items():
        assert overlap(solid, board) < 1e-3, f"{name} hits the board"
        assert len(solid.decompose()) == 1, f"{name} is in pieces"
    assert overlap(base, lid) < 1e-3, "closed lid overlaps the base"
    for name, inlay in inlays.items():
        assert overlap(base + lid, inlay) < 1e-3, f"{name} overlaps the case"
    # The board has to drop in from above
    for z in np.arange(0, 8, 0.5):
        assert overlap(base, board.translate((0, 0, float(z)))) < 1e-3, "board can't drop in"
    holes = {card: card_hole(card) for card in CARDS}
    for card, hole in holes.items():
        assert hole.geom_type == "Polygon" and hole.distance(footprint().exterior) > 3, f"too little plastic outside the {card} hole"
        assert hole.distance(border(card)) > 0.4, f"{card} hole meets the blue outline"
        assert hole.distance(rrect(IN_X, IN_Y, IN_R)) > 1.2, f"{card} hole is too close to the board"
        assert hole.distance(dou_mark()) > 0.8, f"{card} hole meets the DOU mark"
    assert holes["middle"].distance(holes["back"]) > 3, "too little plastic between the holes"
    # The bumps must really catch: lifting the lid has to run into the base
    assert overlap(base, lid.translate((0, 0, 0.5))) > 0.3, "clips don't hold"
    assert outline().buffer(-CHAMFER - 1).contains(dou_mark()), "DOU mark runs off the front card"
    assert overlap(lid.rotate((0, 0, 180)), board) > 1, "the lid would also close the wrong way round"
    assert border().distance(led_window()) > 0.25, "border meets the LED window"
    for name, solid in {"base": base, "lid": lid, **inlays}.items():
        t = to_trimesh(solid)
        t.merge_vertices()
        assert t.is_watertight and t.is_winding_consistent and t.volume > 0, name


def write_3mf(path, objects):
    """objects: [(name, [(part name, solid, color)], (dx, dy))]; parts stay registered."""
    colors, res, items, n = [], [], [], 2
    for name, parts, (dx, dy) in objects:
        ids = []
        for part, solid, color in parts:
            if color not in colors:
                colors.append(color)
            mesh = solid.to_mesh()
            v = "".join(f'<vertex x="{x:.5f}" y="{y:.5f}" z="{z:.5f}"/>' for x, y, z in mesh.vert_properties[:, :3])
            t = "".join(f'<triangle v1="{a}" v2="{b}" v3="{c}"/>' for a, b, c in mesh.tri_verts)
            res.append(f'<object id="{n}" type="model" name="{part}" pid="1" pindex="{colors.index(color)}">'
                       f"<mesh><vertices>{v}</vertices><triangles>{t}</triangles></mesh></object>")
            ids.append(n)
            n += 1
        comps = "".join(f'<component objectid="{i}"/>' for i in ids)
        res.append(f'<object id="{n}" type="model" name="{name}"><components>{comps}</components></object>')
        items.append(f'<item objectid="{n}" transform="1 0 0 0 1 0 0 0 1 {dx} {dy} 0"/>')
        n += 1
    mats = "".join(f'<base name="{c}" displaycolor="{c}"/>' for c in colors)
    model = ('<?xml version="1.0" encoding="UTF-8"?><model unit="millimeter" xml:lang="en-US" '
             'xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02">'
             '<metadata name="Title">Deck USB receiver case</metadata>'
             '<metadata name="Designer">DOU Inc.</metadata>'
             '<metadata name="LicenseTerms">MIT</metadata>'
             f'<resources><basematerials id="1">{mats}</basematerials>{"".join(res)}</resources>'
             f'<build>{"".join(items)}</build></model>')
    files = {
        "[Content_Types].xml": '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>',
        "_rels/.rels": '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>',
        "3D/3dmodel.model": model,
    }
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, text in files.items():  # fixed date: same input, same file
            info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info, text)


def main():
    base, lid = clean(build_base()), clean(build_lid())
    borders, dou = clean(base_borders()), clean(prism(dou_mark(), 0, INLAY))
    rim = clean(prism(border(), TOTAL - INLAY, TOTAL))
    check(base, lid, {"base borders": borders, "DOU mark": dou, "lid border": rim})

    # Print position: outside faces on the bed, no supports
    flip = lambda s: clean(s.rotate((180, 0, 0)).translate((0, 0, TOTAL)))
    lid_p, rim_p = flip(lid), flip(rim)
    for name, solid in {"base": base, "base-borders": borders, "base-dou": dou,
                        "lid": lid_p, "lid-border": rim_p}.items():
        to_trimesh(solid).export(HERE / f"deck-case-{name}.stl")
    white, blue = "#FFFFFF", "#2563EB"
    write_3mf(HERE / "deck-case.3mf", [
        ("Base", [("Base", base, white), ("Card borders", borders, blue), ("DOU mark", dou, blue)], (0, 0)),
        ("Lid", [("Lid", lid_p, white), ("Lid border", rim_p, blue)], (OUT_X + 4, 0)),
    ])
    x0, y0, x1, y1 = footprint().bounds
    print(f"Closed case: {x1 - x0:.2f} x {y1 - y0:.2f} x {TOTAL:.2f} mm")
    loop = card_hole("back")
    corners = np.array(loop.exterior.coords)
    longest = np.linalg.norm(corners[:, None] - corners[None], axis=2).max()
    print(f"Carabiner hole: {longest:.1f} mm long, takes a {2 * polylabel(loop, 0.01).distance(loop.exterior):.1f} mm round bar, "
          f"{loop.distance(footprint().exterior):.1f} mm of plastic outside it")
    print(f"Plastic: {(base + lid).volume() / 1000:.2f} cm3; connector sits {OUT_X / 2 - PCB_X / 2 - USB_OUT:.2f} mm inside the wall")


if __name__ == "__main__":
    main()
