#!/usr/bin/env python3
"""Convert PLATEAU CityGML files (Japan's 3D city models) to binary glTF.

One .glb per input file. Coordinates are local metres around a common origin
(the same for every file, so the layers fit together): +X east, +Y up,
-Z north. Heights stay above sea level.

Each feature keeps only its most detailed level of detail. Polygons are grouped
into one mesh per texture; untextured ones per kind of surface (roof, wall,
carriageway, pavement...), so that the game can map mesh or material names to
ground types. Textures are embedded.

Output files are named after the layer (bldg.glb, tran.glb...). With
--texture-dir, textures are written as files next to them instead, so that
Godot can import them VRAM compressed with mipmaps.

Roads (tran:Road) mostly have no heights in PLATEAU. With --ground, their
polygons at height 0 are subdivided and laid onto that terrain (a dem TIN
file), slightly above it. --terrain-grid replaces the dem's own triangles by
a regular grid sampled from --ground, and lowers the sea below --sea-level to
--seabed, so that a water surface can lie on top.

Usage:
  citygml_to_gltf.py --origin LAT,LON [--codelists DIR] [--ground DEM.gml]
                     [--terrain-grid M --sea-level M --seabed M]
                     [--texture-dir DIR] [--max-texture PX] OUT_DIR FILE.gml...
"""

import argparse
import hashlib
import io
import json
import math
import os
import re
import struct
import sys

import numpy as np
from lxml import etree
from PIL import Image

MAX_TEXTURE = 4096  # px; larger images are scaled down (--max-texture)

GML = "http://www.opengis.net/gml"
APP = "http://www.opengis.net/citygml/appearance/2.0"
XLINK = "http://www.w3.org/1999/xlink"
CORE_MEMBER = "cityObjectMember"
LOD_RE = re.compile(r"^lod(\d)")

# Colours for untextured surfaces, by the local name of their nearest
# classifying element (or "Feature:function").
COLOURS = {
    "RoofSurface": (0.55, 0.5, 0.48),
    "WallSurface": (0.82, 0.8, 0.76),
    "GroundSurface": (0.5, 0.5, 0.5),
    "TrafficArea:1000": (0.3, 0.3, 0.32),
    "TrafficArea:1010": (0.3, 0.3, 0.32),
    "TrafficArea:1020": (0.32, 0.32, 0.34),
    "TrafficArea:2000": (0.62, 0.6, 0.57),
    "AuxiliaryTrafficArea:3000": (0.6, 0.58, 0.55),
    "AuxiliaryTrafficArea:5000": (0.3, 0.45, 0.22),
    "TINRelief": (0.56, 0.55, 0.5),  # mostly paved squares and lots
    "Seabed": (0.35, 0.33, 0.28),
    "WaterBody": (0.2, 0.35, 0.5),
}
DEFAULT_COLOUR = (0.7, 0.7, 0.7)
DRAPED = ("Road",)  # features laid onto --ground
DRAPE_OFFSET = 0.05  # m above the terrain
DRAPE_EDGE = 6.0  # m; longest edge of draped triangles, so they follow the ground


def local(tag):
    return tag.rsplit("}", 1)[-1] if isinstance(tag, str) else ""


class Projection:
    """Geodetic (GRS80) to local east/north metres around an origin.

    A local tangent plane is accurate to millimetres over a few kilometres.
    """

    def __init__(self, lat0, lon0):
        a, e2 = 6378137.0, 0.00669438002290
        s = math.sin(math.radians(lat0))
        w = math.sqrt(1 - e2 * s * s)
        self.lat0, self.lon0 = lat0, lon0
        self.m_per_lat = math.radians(1) * a * (1 - e2) / w ** 3
        self.m_per_lon = math.radians(1) * a / w * math.cos(math.radians(lat0))

    def to_local(self, pts):
        """(N, 3) lat, lon, height -> (N, 3) glTF x, y, z."""
        out = np.empty_like(pts)
        out[:, 0] = (pts[:, 1] - self.lon0) * self.m_per_lon
        out[:, 1] = pts[:, 2]
        out[:, 2] = -(pts[:, 0] - self.lat0) * self.m_per_lat
        return out


class Ground:
    """Terrain height from a dem TIN file, interpolated linearly."""

    def __init__(self, path, proj):
        from scipy.interpolate import LinearNDInterpolator, NearestNDInterpolator
        text = open(path, encoding="utf-8").read()
        lists = re.findall(r"<gml:posList[^>]*>(.*?)</gml:posList>", text, re.S)
        pts = np.array(" ".join(lists).split(), dtype=np.float64).reshape(-1, 3)
        pts = np.unique(proj.to_local(pts).round(3), axis=0)
        xz, y = pts[:, [0, 2]], pts[:, 1]
        self.bounds = (xz.min(axis=0), xz.max(axis=0))
        self.linear = LinearNDInterpolator(xz, y)
        self.nearest = NearestNDInterpolator(xz, y)
        print(f"ground: {len(pts)} points", flush=True)

    def height(self, xz):
        h = self.linear(xz)
        missing = np.isnan(h)
        if missing.any():
            h[missing] = self.nearest(xz[missing])
        return h


def load_codelist(path):
    names = {}
    if path and os.path.exists(path):
        text = open(path, encoding="utf-8").read()
        for d in re.findall(r"<gml:Definition.*?</gml:Definition>", text, re.S):
            n = re.search(r"<gml:name>(.*?)<", d)
            desc = re.search(r"<gml:description>(.*?)<", d)
            if n and desc:
                names[n.group(1)] = desc.group(1)
    return names


# --- triangulation ---------------------------------------------------------

def newell_normal(p):
    n = np.zeros(3)
    q = np.roll(p, -1, axis=0)
    n[0] = np.sum((p[:, 1] - q[:, 1]) * (p[:, 2] + q[:, 2]))
    n[1] = np.sum((p[:, 2] - q[:, 2]) * (p[:, 0] + q[:, 0]))
    n[2] = np.sum((p[:, 0] - q[:, 0]) * (p[:, 1] + q[:, 1]))
    length = np.linalg.norm(n)
    return n / length if length > 1e-12 else None


def area2(a, b, c):
    return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])


def point_in_tri(p, a, b, c):
    return area2(a, b, p) >= 0 and area2(b, c, p) >= 0 and area2(c, a, p) >= 0


def merge_holes(outer, holes, pts2):
    """Join hole rings into the outer ring with bridge edges.

    Rings are index lists into pts2; outer counter-clockwise, holes clockwise.
    """
    ring = list(outer)
    for hole in sorted(holes, key=lambda h: -max(pts2[i][0] for i in h)):
        hi = max(range(len(hole)), key=lambda k: pts2[hole[k]][0])
        hp = pts2[hole[hi]]
        # Nearest outer vertex to the right-most hole vertex whose bridge
        # crosses no edge; good enough for the simple holes in city models.
        best, best_d = None, None
        for k, idx in enumerate(ring):
            p = pts2[idx]
            d = (p[0] - hp[0]) ** 2 + (p[1] - hp[1]) ** 2
            if best_d is None or d < best_d:
                if not bridge_crosses(hp, p, ring, pts2):
                    best, best_d = k, d
        if best is None:
            continue
        hole_seq = hole[hi:] + hole[:hi] + [hole[hi]]
        ring = ring[: best + 1] + hole_seq + ring[best:]
    return ring


def segments_cross(a, b, c, d):
    d1, d2 = area2(a, b, c), area2(a, b, d)
    d3, d4 = area2(c, d, a), area2(c, d, b)
    return ((d1 > 0) != (d2 > 0)) and ((d3 > 0) != (d4 > 0)) and \
        abs(d1) > 1e-12 and abs(d2) > 1e-12 and abs(d3) > 1e-12 and abs(d4) > 1e-12


def bridge_crosses(a, b, ring, pts2):
    n = len(ring)
    for k in range(n):
        c, d = pts2[ring[k]], pts2[ring[(k + 1) % n]]
        if segments_cross(a, b, c, d):
            return True
    return False


def ear_clip(ring, pts2):
    """Triangulate a counter-clockwise ring (index list). Returns index triples."""
    tris = []
    v = list(ring)
    guard = 0
    while len(v) > 3 and guard < 10 * len(ring) + 10:
        guard += 1
        n = len(v)
        cut = False
        for k in range(n):
            ia, ib, ic = v[k - 1], v[k], v[(k + 1) % n]
            a, b, c = pts2[ia], pts2[ib], pts2[ic]
            if area2(a, b, c) <= 1e-14:
                continue
            ok = True
            for j in v:
                if j in (ia, ib, ic):
                    continue
                p = pts2[j]
                if (p[0], p[1]) in ((a[0], a[1]), (b[0], b[1]), (c[0], c[1])):
                    continue
                if point_in_tri(p, a, b, c):
                    ok = False
                    break
            if ok:
                tris.append((ia, ib, ic))
                del v[k]
                cut = True
                break
        if not cut:
            # Degenerate or self-touching: fall back to a fan for the rest.
            for k in range(1, len(v) - 1):
                tris.append((v[0], v[k], v[k + 1]))
            return tris
    if len(v) == 3:
        tris.append(tuple(v))
    return tris


def triangulate(rings3):
    """rings3: list of (N, 3) arrays, first is the exterior.

    Returns (points (M, 3), triangles (K, 3) indices, normal) or None.
    """
    normal = newell_normal(rings3[0])
    if normal is None:
        return None
    pts = np.concatenate(rings3)
    if len(rings3) == 1 and len(pts) == 3:
        return pts, np.array([[0, 1, 2]]), normal
    # Basis of the polygon's plane; (u, v, normal) right-handed so that the
    # exterior ring is counter-clockwise in 2D.
    helper = np.array([0.0, 1.0, 0.0]) if abs(normal[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    u = np.cross(helper, normal)
    u /= np.linalg.norm(u)
    v = np.cross(normal, u)
    pts2 = np.stack([pts @ u, pts @ v], axis=1).tolist()
    rings, start = [], 0
    for r in rings3:
        rings.append(list(range(start, start + len(r))))
        start += len(r)
    outer = rings[0]
    holes = []
    for h in rings[1:]:
        if signed_area(h, pts2) > 0:
            h = h[::-1]
        holes.append(h)
    if signed_area(outer, pts2) < 0:
        outer = outer[::-1]
    ring = merge_holes(outer, holes, pts2) if holes else outer
    tris = ear_clip(ring, pts2)
    if not tris:
        return None
    return pts, np.array(tris), normal


def signed_area(ring, pts2):
    s = 0.0
    for k in range(len(ring)):
        a, b = pts2[ring[k]], pts2[ring[(k + 1) % len(ring)]]
        s += a[0] * b[1] - b[0] * a[1]
    return s / 2


# --- reading ---------------------------------------------------------------

def parse_poslist(el):
    vals = np.array(el.text.split(), dtype=np.float64).reshape(-1, 3)
    if len(vals) > 1 and np.allclose(vals[0], vals[-1]):
        vals = vals[:-1]
    return vals


def read_appearance(path):
    """Ring id -> (image path, (N, 2) uv); polygon id -> colour."""
    textures, colours = {}, {}
    for _, el in etree.iterparse(path, events=("end",),
                                 tag=(f"{{{APP}}}ParameterizedTexture", f"{{{APP}}}X3DMaterial")):
        if local(el.tag) == "ParameterizedTexture":
            uri = el.findtext(f"{{{APP}}}imageURI")
            for tc in el.iter(f"{{{APP}}}textureCoordinates"):
                uv = np.array(tc.text.split(), dtype=np.float64).reshape(-1, 2)
                textures[tc.get("ring").lstrip("#")] = (uri, uv)
        else:
            col = el.findtext(f"{{{APP}}}diffuseColor")
            if col:
                rgb = tuple(float(c) for c in col.split()[:3])
                for t in el.iter(f"{{{APP}}}target"):
                    colours[t.text.strip().lstrip("#")] = rgb
        el.clear()
    return textures, colours


def classify(poly, feature, codelists):
    """Name of the surface kind for an untextured polygon."""
    el = poly.getparent()
    while el is not None and el is not feature.getparent():
        name = local(el.tag)
        if name in ("RoofSurface", "WallSurface", "GroundSurface", "OuterCeilingSurface",
                    "OuterFloorSurface", "ClosureSurface", "TINRelief", "WaterBody"):
            return name
        if name in ("TrafficArea", "AuxiliaryTrafficArea"):
            fn = None
            for child in el:
                if local(child.tag) == "function":
                    fn = child.text.strip()
                    break
            return f"{name}:{fn}" if fn else name
        el = el.getparent()
    return local(feature.tag)


def polygon_lod(poly, feature):
    el = poly.getparent()
    while el is not None and el is not feature:
        m = LOD_RE.match(local(el.tag))
        if m:
            return int(m.group(1))
        el = el.getparent()
    return -1


class Group:
    def __init__(self, name, image=None, colour=None):
        self.name, self.image, self.colour = name, image, colour
        self.pos, self.nrm, self.uv, self.idx = [], [], [], []
        self.count = 0


def convert(path, out_dir, proj, codelists, stats, opts):
    ground = opts.ground_data
    textures, colours = read_appearance(path)
    groups = {}
    base_dir = os.path.dirname(path)
    n_features = 0
    for _, member in etree.iterparse(path, events=("end",), tag=f"{{{'http://www.opengis.net/citygml/2.0'}}}{CORE_MEMBER}"):
        feature = next((c for c in member if isinstance(c.tag, str)), None)
        if feature is None:
            continue
        n_features += 1
        polys = [p for p in feature.iter(f"{{{GML}}}Polygon", f"{{{GML}}}Triangle")]
        lods = [polygon_lod(p, feature) for p in polys]
        best = max(lods) if lods else -1
        triangles = []
        for poly, lod in zip(polys, lods):
            if lod != best:
                continue
            if local(poly.tag) == "Triangle":
                triangles.append(poly)
            else:
                add_polygon(poly, feature, groups, textures, colours, base_dir, proj, codelists, stats,
                            ground if ground and local(feature.tag) in DRAPED else None)
        if triangles:
            if opts.terrain_grid:
                add_terrain_grid(ground, opts, groups, stats)
            else:
                add_triangles(triangles, feature, groups, proj, codelists, stats)
        # No member.clear(): lxml took many minutes to free the terrain's
        # 500 000 triangles. The files fit in memory.
    name = layer_name(path)
    out = os.path.join(out_dir, name + ".glb")
    write_glb(out, groups, codelists, name, opts)
    tri = sum(len(g.idx) // 3 for g in groups.values())
    print(f"{name}: {n_features} features, {len(groups)} meshes, {tri} triangles -> {out}"
          f" ({os.path.getsize(out) / 1e6:.1f} MB)", flush=True)


def layer_name(path):
    """bldg for 53393681_bldg_6697_203040.gml."""
    parts = os.path.splitext(os.path.basename(path))[0].split("_")
    return parts[1] if len(parts) > 1 else parts[0]


def add_terrain_grid(ground, opts, groups, stats):
    """A regular grid sampled from the ground, with the sea lowered."""
    if ground is None:
        raise SystemExit("--terrain-grid needs --ground")
    lo, hi = ground.bounds
    step = opts.terrain_grid
    xs = np.arange(lo[0], hi[0] + step / 2, step)
    zs = np.arange(lo[1], hi[1] + step / 2, step)
    gx, gz = np.meshgrid(xs, zs)
    h = ground.height(np.stack([gx.ravel(), gz.ravel()], axis=1)).reshape(gx.shape)
    h[h < opts.sea_level] = opts.seabed
    # Smooth normals from the height gradient.
    dz, dx = np.gradient(h, step)
    normals = np.stack([-dx, np.ones_like(h), -dz], axis=-1)
    normals /= np.linalg.norm(normals, axis=-1, keepdims=True)
    pos = np.stack([gx, h, gz], axis=-1).reshape(-1, 3)
    nz, nx = gx.shape
    i = np.arange(nz - 1)[:, None] * nx + np.arange(nx - 1)[None, :]
    i = i.ravel()
    # Counter-clockwise seen from above (+Y), with -Z north.
    quads = np.stack([i, i + nx, i + 1, i + 1, i + nx, i + nx + 1], axis=1).reshape(-1, 3)
    sea = h.ravel()[quads].max(axis=1) <= opts.seabed + 0.01
    for kind, tris in (("TINRelief", quads[~sea]), ("Seabed", quads[sea])):
        if not len(tris):
            continue
        used, inverse = np.unique(tris, return_inverse=True)
        g = Group(kind, colour=COLOURS.get(kind, DEFAULT_COLOUR))
        g.pos.append(pos[used].astype(np.float32))
        g.nrm.append(normals.reshape(-1, 3)[used].astype(np.float32))
        g.uv.append(np.zeros((len(used), 2), np.float32))
        g.idx.extend(inverse.ravel().tolist())
        g.count = len(used)
        groups[("kind", kind)] = g
        stats["polygons"] += len(tris)


def subdivide(pts, uv, tris, max_edge):
    """Halve the longest edge of each triangle until all edges are at most
    max_edge long. Long thin triangles (common in roads) are only cut across."""
    out_p, out_uv = list(pts), list(uv)
    out_t = []
    stack = [tuple(t) for t in tris]
    while stack:
        t = stack.pop()
        edges = [(np.linalg.norm(out_p[t[k]] - out_p[t[(k + 1) % 3]]), k) for k in range(3)]
        longest, k = max(edges)
        if longest <= max_edge:
            out_t.append(t)
            continue
        a, b, c = t[k], t[(k + 1) % 3], t[(k + 2) % 3]
        out_p.append((out_p[a] + out_p[b]) / 2)
        out_uv.append((out_uv[a] + out_uv[b]) / 2)
        m = len(out_p) - 1
        stack.append((a, m, c))
        stack.append((m, b, c))
    return np.array(out_p), np.array(out_uv), np.array(out_t)


def add_triangles(triangles, feature, groups, proj, codelists, stats):
    """Untextured triangles (terrain TINs) at once: per-polygon work is too slow
    for the hundreds of thousands of them."""
    kind = classify(triangles[0], feature, codelists)
    text = " ".join(t.find(f"{{{GML}}}exterior/{{{GML}}}LinearRing/{{{GML}}}posList").text
                    for t in triangles)
    pts = np.array(text.split(), dtype=np.float64).reshape(len(triangles), -1, 3)
    if pts.shape[1] != 4:
        raise ValueError(f"triangles with {pts.shape[1]} points")
    pts = proj.to_local(pts[:, :3].reshape(-1, 3)).reshape(-1, 3, 3)
    normal = np.cross(pts[:, 1] - pts[:, 0], pts[:, 2] - pts[:, 0])
    length = np.linalg.norm(normal, axis=1)
    keep = length > 1e-9
    stats["skipped"] += int((~keep).sum())
    pts, normal = pts[keep], normal[keep] / length[keep, None]
    colour = COLOURS.get(kind, DEFAULT_COLOUR)
    key = ("kind", kind, colour)
    if key not in groups:
        groups[key] = Group(kind, colour=colour)
    g = groups[key]
    n = len(pts) * 3
    g.pos.append(pts.reshape(-1, 3).astype(np.float32))
    g.nrm.append(np.repeat(normal, 3, axis=0).astype(np.float32))
    g.uv.append(np.zeros((n, 2), np.float32))
    g.idx.extend(range(g.count, g.count + n))
    g.count += n
    stats["polygons"] += len(pts)


def add_polygon(poly, feature, groups, textures, colours, base_dir, proj, codelists, stats,
                ground=None):
    ext = poly.find(f"{{{GML}}}exterior/{{{GML}}}LinearRing")
    if ext is None:
        stats["skipped"] += 1
        return
    rings_el = [ext] + poly.findall(f"{{{GML}}}interior/{{{GML}}}LinearRing")
    rings, uvs, image = [], [], None
    for k, r in enumerate(rings_el):
        pl = r.find(f"{{{GML}}}posList")
        if pl is None or not pl.text:
            stats["skipped"] += 1
            return
        pts = parse_poslist(pl)
        if len(pts) < 3:
            if k == 0:
                stats["skipped"] += 1
                return
            continue
        rings.append(proj.to_local(pts))
        tex = textures.get(r.get(f"{{{GML}}}id"))
        if k == 0 and tex:
            image = os.path.join(base_dir, tex[0])
        uv = tex[1] if tex else None
        if uv is not None and len(uv) == len(pts) + 1:
            uv = uv[:-1]
        uvs.append(uv if uv is not None and len(uv) == len(pts) else None)
    # Only polygons without any height are draped; the rest is already placed.
    drape = ground is not None and all(np.abs(r[:, 1]).max() < 0.01 for r in rings)
    if image and any(u is None for u in uvs):
        image = None
    if image and not os.path.exists(image):
        stats["missing_textures"].add(image)
        image = None
    res = triangulate(rings)
    if res is None:
        stats["skipped"] += 1
        return
    pts, tris, normal = res
    if image:
        key = ("tex", image)
        if key not in groups:
            groups[key] = Group(f"tex_{os.path.splitext(os.path.basename(image))[0]}", image=image)
        uv = np.concatenate(uvs)
    else:
        kind = classify(poly, feature, codelists)
        colour = colours.get(poly.get(f"{{{GML}}}id")) or COLOURS.get(kind, DEFAULT_COLOUR)
        key = ("kind", kind, colour)
        if key not in groups:
            groups[key] = Group(kind, colour=colour)
        uv = np.zeros((len(pts), 2))
    if drape:
        pts, uv, tris = subdivide(pts, uv, tris, DRAPE_EDGE)
        pts[:, 1] = ground.height(pts[:, [0, 2]]) + DRAPE_OFFSET
        normal = np.array([0.0, 1.0, 0.0])
    g = groups[key]
    g.pos.append(pts.astype(np.float32))
    g.nrm.append(np.tile(normal.astype(np.float32), (len(pts), 1)))
    g.uv.append(np.stack([uv[:, 0], 1.0 - uv[:, 1]], axis=1).astype(np.float32))
    g.idx.extend((tris + g.count).ravel().tolist())
    g.count += len(pts)
    stats["polygons"] += 1


# --- writing ---------------------------------------------------------------

def material_name(group):
    """Plain ASCII, so that levels can map it to a ground type."""
    return group.name.replace(":", "_")


def mesh_name(group, codelists):
    """The material name, with the code's meaning if known."""
    if ":" in group.name:
        feat, code = group.name.split(":", 1)
        label = codelists.get(feat, {}).get(code)
        if label:
            return f"{feat}_{code} ({label})"
    return material_name(group)


def ascii_name(name):
    """File names in plain ASCII, unique through a hash of the original."""
    clean = re.sub(r"[^A-Za-z0-9_-]+", "_", name).strip("_")
    if clean == name:
        return name
    return f"{clean}_{hashlib.md5(name.encode()).hexdigest()[:6]}"


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def load_image(path, max_size=MAX_TEXTURE):
    """Image bytes for glTF: JPEG or PNG, at most MAX_TEXTURE px.

    Returns (bytes, mime type, has transparency). Other formats (the trees
    come as TIFF) are converted; PNG is kept for images with transparency.
    """
    im = Image.open(path)
    alpha = im.mode in ("RGBA", "LA") or (im.mode == "P" and "transparency" in im.info)
    if alpha:
        im = im.convert("RGBA")
        alpha = im.getchannel("A").getextrema()[0] < 255
    fits = max(im.size) <= max_size
    if fits and im.format == "JPEG" and im.mode in ("RGB", "L"):
        return open(path, "rb").read(), "image/jpeg", False
    if fits and im.format == "PNG" and not alpha:
        return open(path, "rb").read(), "image/png", False
    if not fits:
        scale = max_size / max(im.size)
        im = im.resize((max(1, round(im.width * scale)), max(1, round(im.height * scale))), Image.LANCZOS)
    buf = io.BytesIO()
    if alpha:
        im.save(buf, "PNG", optimize=True)
        return buf.getvalue(), "image/png", True
    im.convert("RGB").save(buf, "JPEG", quality=90)
    return buf.getvalue(), "image/jpeg", False


def write_glb(out, groups, codelists, layer, opts):
    gltf = {
        "asset": {"version": "2.0", "generator": "car-3d-world citygml_to_gltf.py"},
        "scene": 0, "scenes": [{"nodes": []}], "nodes": [], "meshes": [],
        "materials": [], "accessors": [], "bufferViews": [], "buffers": [],
    }
    blob = bytearray()

    def view(data, target=None):
        while len(blob) % 4:
            blob.append(0)
        bv = {"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)}
        if target:
            bv["target"] = target
        blob.extend(data)
        gltf["bufferViews"].append(bv)
        return len(gltf["bufferViews"]) - 1

    def accessor(arr, ctype, typ, target, minmax=False):
        acc = {"bufferView": view(arr.tobytes(), target), "componentType": ctype,
               "count": len(arr), "type": typ}
        if minmax:
            acc["min"] = arr.min(axis=0).tolist()
            acc["max"] = arr.max(axis=0).tolist()
        gltf["accessors"].append(acc)
        return len(gltf["accessors"]) - 1

    images = {}
    for g in groups.values():
        if not g.idx:
            continue
        mat = {"name": material_name(g), "doubleSided": True,
               "pbrMetallicRoughness": {"metallicFactor": 0.0, "roughnessFactor": 0.9}}
        if g.image:
            if g.image not in images:
                data, mime, alpha = load_image(g.image, opts.max_texture)
                image = {"name": os.path.basename(g.image)}
                if opts.texture_dir:
                    ext = ".png" if mime == "image/png" else ".jpg"
                    stem = ascii_name(os.path.splitext(os.path.basename(g.image))[0])
                    uri = f"{opts.texture_dir}/{layer}_{stem}{ext}"
                    with open(os.path.join(os.path.dirname(out), uri), "wb") as f:
                        f.write(data)
                    image["uri"] = uri
                else:
                    image.update({"mimeType": mime, "bufferView": view(data)})
                gltf.setdefault("images", []).append(image)
                gltf.setdefault("textures", []).append({"source": len(gltf["images"]) - 1})
                images[g.image] = (len(gltf["textures"]) - 1, alpha)
            index, alpha = images[g.image]
            mat["pbrMetallicRoughness"]["baseColorTexture"] = {"index": index}
            if alpha:
                mat["alphaMode"] = "MASK"
        else:
            # glTF colours are linear; ours and CityGML's are sRGB.
            mat["pbrMetallicRoughness"]["baseColorFactor"] = [srgb_to_linear(c) for c in g.colour] + [1.0]
        gltf["materials"].append(mat)
        pos = np.concatenate(g.pos)
        idx = np.array(g.idx, dtype=np.uint32)
        prim = {
            "attributes": {
                "POSITION": accessor(pos, 5126, "VEC3", 34962, minmax=True),
                "NORMAL": accessor(np.concatenate(g.nrm), 5126, "VEC3", 34962),
            },
            "indices": accessor(idx, 5125, "SCALAR", 34963),
            "material": len(gltf["materials"]) - 1,
        }
        if g.image:
            prim["attributes"]["TEXCOORD_0"] = accessor(np.concatenate(g.uv), 5126, "VEC2", 34962)
        name = mesh_name(g, codelists)
        gltf["meshes"].append({"name": name, "primitives": [prim]})
        gltf["nodes"].append({"name": name, "mesh": len(gltf["meshes"]) - 1})
        gltf["scenes"][0]["nodes"].append(len(gltf["nodes"]) - 1)
    gltf["buffers"].append({"byteLength": len(blob)})
    js = json.dumps(gltf, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    js += b" " * (-len(js) % 4)
    while len(blob) % 4:
        blob.append(0)
    with open(out, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(blob)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A))
        f.write(js)
        f.write(struct.pack("<II", len(blob), 0x004E4942))
        f.write(blob)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--origin", required=True, help="LAT,LON of the local origin")
    ap.add_argument("--codelists", help="folder with the PLATEAU code list XML files")
    ap.add_argument("--ground", help="dem file to lay the roads onto")
    ap.add_argument("--terrain-grid", type=float, help="spacing in m of a regular terrain grid")
    ap.add_argument("--sea-level", type=float, default=0.5, help="terrain below it is sea (m)")
    ap.add_argument("--seabed", type=float, default=-3.0, help="height of the lowered sea floor (m)")
    ap.add_argument("--texture-dir", help="write textures into OUT_DIR/DIR instead of embedding them")
    ap.add_argument("--max-texture", type=int, default=MAX_TEXTURE, help="largest texture size (px)")
    ap.add_argument("out_dir")
    ap.add_argument("files", nargs="+")
    args = ap.parse_args()
    lat0, lon0 = (float(x) for x in args.origin.split(","))
    proj = Projection(lat0, lon0)
    codelists = {}
    if args.codelists:
        for feat in ("TrafficArea", "AuxiliaryTrafficArea"):
            codelists[feat] = load_codelist(os.path.join(args.codelists, f"{feat}_function.xml"))
    os.makedirs(args.out_dir, exist_ok=True)
    args.ground_data = Ground(args.ground, proj) if args.ground else None
    if args.texture_dir:
        os.makedirs(os.path.join(args.out_dir, args.texture_dir), exist_ok=True)
    for path in args.files:
        stats = {"polygons": 0, "skipped": 0, "missing_textures": set()}
        convert(path, args.out_dir, proj, codelists, stats, args)
        if stats["skipped"] or stats["missing_textures"]:
            print(f"  skipped {stats['skipped']} polygons, "
                  f"{len(stats['missing_textures'])} missing textures", file=sys.stderr)


if __name__ == "__main__":
    main()
