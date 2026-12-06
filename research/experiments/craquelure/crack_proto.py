#!/usr/bin/env python3
"""Feasibility prototype: procedural paint-crack ("craquelure") generator.

Geometry algorithm only (the product will be a Swift engine in an FCP/Motion
plug-in).  Single file.  Run:  python3 crack_proto.py --out out/

Pipeline: alpha -> analysis space (long edge 1024) -> paint mask -> SDF ->
corner score -> seeds (smooth-field priority, Poisson spacing) -> directed
growth (polyline graph with birth times) -> CPU raster (cut-out composite).

All lengths in the parameter table are fractions of the analysis long edge
unless stated otherwise.  Angles are degrees in the table, radians in code.
"""
import argparse
import hashlib
import json
import math
import os
import struct
import time

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from scipy import sparse

# --------------------------------------------------------------------------
# Default parameters (final values after iteration; see RESULTS.md)
# --------------------------------------------------------------------------
DEFAULTS = dict(
    analysis_long=1024,   # px, fixed analysis resolution (long edge)
    threshold=0.5,        # alpha binarisation
    alpha_quant=0,        # >0: round analysis alpha to this many levels (experiment E2 only)
    sdf_blur=1.5,         # px sigma, blur of SDF before taking the gradient
    # --- corner score / seed weights
    corner_r=0.015,       # disk radius for the corner score
    corner_r2=0.005,      # second, smaller disk (min of both); 0 = off
    corner_dead=0.03,     # dead zone above 0.5 before a pixel counts as corner
    corner_sat=0.68,      # score at which the corner term saturates at 1 (ideal 90 deg corner = 0.75)
    subpixel_sdf=True,    # correct the binary EDT with the soft alpha of the nearest boundary pixel
    corner_bias=2.0,      # exponent on the normalised corner term
    w_corner=1.0,         # weight of the corner term
    w_edge=0.03,          # uniform weight for every boundary pixel
    w_outer=0.12,         # additional weight on the outer border
    convex_lo=0.38,       # edge/outer weights fade to 0 between score 0.45 and this (convex paint corners)
    prio_cell=0.05,       # lattice size of the smooth seed-priority field
    # --- seeding
    density=2.0,          # seeds per unit of perimeter (perimeter / long edge)
    seed_spacing=0.06,    # Poisson-disk minimum distance between seeds
    coverage=1.2,         # total crack length budget (x long edge)
    # --- growth
    step=0.004,           # polyline step
    spread=15.0,          # deg, +- direction jitter on straight edges
    corner_fan=40.0,      # deg, +- direction jitter at corners (about bisector)
    curvature=0.55,       # rad amplitude of broad heading noise
    curv_len=0.10,        # wavelength (lattice spacing) of broad noise
    roughness=0.18,       # rad amplitude of fine heading noise
    rough_len=0.014,      # wavelength of fine noise
    max_turn=7.0,         # deg per step, steering rate limit
    root_zone=0.025,      # arc length in which the crack must move away from its root edge
    edge_zone=0.03,       # SDF distance under which it steers to hit the edge at 90 deg
    hug_limit=0.045,      # arc length a crack may run inside edge_zone before it is forced into the edge
    sense=0.025,          # distance at which another crack is sensed (steer to 90 deg)
    eps=0.005,            # distance at which it snaps onto another crack (T-junction)
    len_min=0.03,         # short cracks: log-uniform length range
    len_max=0.14,
    through_prob=0.3,     # probability that a main crack runs until it hits something
    max_len=0.6,          # hard cap for "through" cracks
    min_keep=0.015,       # cracks shorter than this are discarded
    # --- branching
    branch_rate=1.5,      # expected branches per unit crack length
    branch_min_s=0.03,    # no branch closer than this to the root
    branch_gap=0.05,      # min arc distance between two branches of one crack
    branch_angle_min=25.0,
    branch_angle_max=60.0,
    branch_width=0.6,     # child width factor
    branch_len=0.7,       # child length factor
    branch_through=0.2,   # child "through" probability
    max_depth=2,
    # --- time
    stagger=0.25,         # main cracks start at random t offsets up to this x 0.25 x long edge
    # --- raster
    width=0.003,          # full crack width
    taper_pow=0.8,        # free-tip width profile (1 - s/L)^p
    width_noise=0.25,     # along-length width modulation depth
    tip_tau=0.08,         # growth: tip taper duration in normalised t
    # --- limits / options
    max_vertices=4096,
    anchor='centroid',    # 'centroid' or 'origin' for the smooth priority field
    frame_is_edge=False,  # treat the image frame as a paint edge
)

M64 = (1 << 64) - 1
END_TIP, END_EDGE, END_JUNCTION, END_FRAME = 0, 1, 2, 3
END_NAMES = {0: 'tip', 1: 'edge', 2: 'junction', 3: 'frame'}


# --------------------------------------------------------------------------
# Portable PRNG / hashing (SplitMix64).  No Python `random`, no numpy RNG.
# --------------------------------------------------------------------------
def mix64(z):
    z = (z + 0x9E3779B97F4A7C15) & M64
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M64
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M64
    return z ^ (z >> 31)


def hash_ints(*vals):
    h = 0x243F6A8885A308D3
    for v in vals:
        h = mix64(h ^ (int(v) & M64))
    return h


def u01(h):
    return (h >> 11) * (1.0 / 9007199254740992.0)


class SplitMix64:
    def __init__(self, seed):
        self.s = int(seed) & M64

    def next(self):
        self.s = (self.s + 0x9E3779B97F4A7C15) & M64
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M64
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M64
        return z ^ (z >> 31)

    def uniform(self):
        return u01(self.next())


def noise1(key, x):
    """1-D smooth noise in ~[-1,1]: Catmull-Rom through hashed lattice values."""
    i = math.floor(x)
    f = x - i
    p0, p1, p2, p3 = [u01(hash_ints(key, i - 1 + k)) * 2.0 - 1.0 for k in range(4)]
    return 0.5 * ((2 * p1) + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * f * f * f)


def vnoise2(key, x, y, cache):
    """2-D value noise in (0,1), quintic fade, hashed lattice."""
    ix = math.floor(x)
    iy = math.floor(y)
    fx = x - ix
    fy = y - iy

    def lat(a, b):
        k = (a, b)
        v = cache.get(k)
        if v is None:
            v = u01(hash_ints(key, a, b))
            cache[k] = v
        return v
    wx = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
    wy = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
    a = lat(ix, iy) + (lat(ix + 1, iy) - lat(ix, iy)) * wx
    b = lat(ix, iy + 1) + (lat(ix + 1, iy + 1) - lat(ix, iy + 1)) * wx
    return a + (b - a) * wy


def wrap_angle(a):
    return (a + math.pi) % (2 * math.pi) - math.pi


# --------------------------------------------------------------------------
# Test stencils
# --------------------------------------------------------------------------
FONTS = {
    'sans': '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
    'sans2': '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
    'black': '/usr/share/fonts/opentype/inter/Inter-Black.otf',
    'serif': '/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf',
    'thin': '/usr/share/fonts/opentype/inter/Inter-Thin.otf',
}


def rrect_alpha(W, H, x0, y0, x1, y1, rad):
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    px = xx + 0.5
    py = yy + 0.5
    cx, cy, hx, hy = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2, (y1 - y0) / 2
    rad = min(rad, hx, hy)
    qx = np.abs(px - cx) - (hx - rad)
    qy = np.abs(py - cy) - (hy - rad)
    d = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - rad
    return np.clip(0.5 - d, 0, 1)


def text_alpha(W, H, text, font_path, box, wfrac=0.76, hfrac=0.56):
    """Antialiased text coverage, fitted and centred into box (px floats)."""
    if not text:
        return np.zeros((H, W), np.float32)
    x0, y0, x1, y1 = box
    ref = ImageFont.truetype(font_path, 200)
    l, t, r, b = ref.getbbox(text)
    scale = min(wfrac * (x1 - x0) / (r - l), hfrac * (y1 - y0) / (b - t))
    font = ImageFont.truetype(font_path, 200 * scale)
    l, t, r, b = font.getbbox(text)
    img = Image.new('L', (W, H), 0)
    ImageDraw.Draw(img).text(((x0 + x1) / 2 - (l + r) / 2, (y0 + y1) / 2 - (t + b) / 2),
                             text, fill=255, font=font)
    return np.asarray(img, np.float32) / 255.0


def render_stencil(W, H, text='Tram', font='sans', plate=(0.19, 0.22, 0.81, 0.78),
                   radius=0.02, positive=False):
    """Plate (alpha 1) with the text knocked out.  plate = fractions of W,H;
    radius = fraction of H.  positive=True: no plate, the letters are paint."""
    box = (plate[0] * W, plate[1] * H, plate[2] * W, plate[3] * H)
    ta = text_alpha(W, H, text, FONTS[font], box)
    if positive:
        return ta
    return (rrect_alpha(W, H, *box, radius * H) * (1.0 - ta)).astype(np.float32)


def box_down(a, k):
    H, W = a.shape
    return a.reshape(H // k, k, W // k, k).mean(axis=(1, 3))


# --------------------------------------------------------------------------
# Stage 2: analysis space
# --------------------------------------------------------------------------
def resample_matrix(n_out, n_src, off=0.0):
    """Row-stochastic resampling weights.  Downscale: exact area average (box).
    Upscale: bilinear.  `off` shifts the sampling window (source px)."""
    scale = n_src / n_out
    rows, cols, vals = [], [], []
    if scale >= 1.0:
        for i in range(n_out):
            a = i * scale + off
            b = a + scale
            for j in range(max(0, math.floor(a)), min(n_src, math.ceil(b))):
                w = min(b, j + 1) - max(a, j)
                if w > 0:
                    rows.append(i); cols.append(j); vals.append(w / scale)
    else:
        for i in range(n_out):
            c = (i + 0.5) * scale + off - 0.5
            j = math.floor(c)
            f = c - j
            for jj, w in ((j, 1 - f), (j + 1, f)):
                rows.append(i); cols.append(min(max(jj, 0), n_src - 1)); vals.append(w)
    return sparse.csr_matrix((vals, (rows, cols)), shape=(n_out, n_src))


def to_analysis(alpha, P, shift=(0.0, 0.0)):
    """Resample alpha to the analysis grid.  shift = content shift in analysis px."""
    H, W = alpha.shape
    L = P['analysis_long']
    if W >= H:
        aw, ah = L, max(1, round(L * H / W))
    else:
        ah, aw = L, max(1, round(L * W / H))
    My = resample_matrix(ah, H, -shift[1] * H / ah)
    Mx = resample_matrix(aw, W, -shift[0] * W / aw)
    tmp = My @ alpha.astype(np.float64)
    return np.ascontiguousarray((Mx @ tmp.T).T)


def disk_mean(a, r, outside_is_paint_edge=True):
    """Mean of `a` over an antialiased disk of radius r.  Outside the frame the
    image is edge-replicated (default) or treated as non-paint (frame_is_edge)."""
    R = int(math.ceil(r)) + 1
    ap = np.pad(a, R, mode='edge') if outside_is_paint_edge else np.pad(a, R, constant_values=0.0)
    yy, xx = np.mgrid[-R:R + 1, -R:R + 1]
    k = np.clip(r + 0.5 - np.hypot(xx, yy), 0, 1)
    k /= k.sum()
    kp = np.zeros_like(ap)
    kp[:2 * R + 1, :2 * R + 1] = k
    kp = np.roll(kp, (-R, -R), axis=(0, 1))
    out = np.fft.irfft2(np.fft.rfft2(ap) * np.fft.rfft2(kp), s=ap.shape)
    return out[R:-R, R:-R]


def analyse(alpha_src, P, shift=(0.0, 0.0), timings=None):
    T = timings if timings is not None else {}
    t0 = time.perf_counter()
    a = to_analysis(alpha_src, P, shift)
    if P['alpha_quant'] > 0:
        a = np.round(a * P['alpha_quant']) / P['alpha_quant']
    T['resample'] = time.perf_counter() - t0

    t0 = time.perf_counter()
    mask = a >= P['threshold']
    H, W = mask.shape
    L = float(max(H, W))
    A = dict(alpha=a, mask=mask, W=W, H=H, L=L)
    pad = 1 if P['frame_is_edge'] else 0
    mp = np.pad(mask, pad, constant_values=False) if pad else mask
    ap = np.pad(a, pad, constant_values=0.0) if pad else a
    if not mp.any():
        sd = np.full(mask.shape, -L)
    elif mp.all():
        sd = np.full(mask.shape, L)
    else:
        if P['subpixel_sdf']:
            # 1-D derivation: edge = q - 0.5 + alpha[q] for the nearest pixel q across the edge
            d_in, ii = ndi.distance_transform_edt(mp, return_indices=True)
            d_out, io = ndi.distance_transform_edt(~mp, return_indices=True)
            sdp = np.where(mp, d_in - 0.5 + ap[ii[0], ii[1]], -(d_out + 0.5 - ap[io[0], io[1]]))
        else:
            sdp = np.where(mp, ndi.distance_transform_edt(mp) - 0.5,
                           -(ndi.distance_transform_edt(~mp) - 0.5))
        sd = sdp[pad:sdp.shape[0] - pad, pad:sdp.shape[1] - pad] if pad else sdp
    sdb = ndi.gaussian_filter(sd, P['sdf_blur'], mode='nearest')
    gy, gx = np.gradient(sdb)
    A.update(sd=sd, gx=gx, gy=gy)
    T['sdf'] = time.perf_counter() - t0

    t0 = time.perf_counter()
    S = disk_mean(a, P['corner_r'] * L, not P['frame_is_edge'])
    S2 = disk_mean(a, P['corner_r2'] * L, not P['frame_is_edge']) if P['corner_r2'] > 0 else None
    sgy, sgx = np.gradient(S)
    # boundary: paint pixels with a 4-neighbour that is not paint
    mpad = np.pad(mask, 1, constant_values=not P['frame_is_edge'])
    nb = ~mpad[:-2, 1:-1] | ~mpad[2:, 1:-1] | ~mpad[1:-1, :-2] | ~mpad[1:-1, 2:]
    boundary = mask & nb
    # outer border: boundary pixels next to non-paint connected to the frame
    lab, n = ndi.label(~mpad if P['frame_is_edge'] else ~mask)
    outer = np.zeros_like(mask)
    if n:
        fr = np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))
        om = np.isin(lab, fr[fr > 0])
        if not P['frame_is_edge']:
            om = np.pad(om, 1, constant_values=False)
        outer = boundary & (om[:-2, 1:-1] | om[2:, 1:-1] | om[1:-1, :-2] | om[1:-1, 2:])
    msum = a.sum()
    if msum > 0:
        cy = float((a.sum(axis=1) * (np.arange(H) + 0.5)).sum() / msum)
        cx = float((a.sum(axis=0) * (np.arange(W) + 0.5)).sum() / msum)
    else:
        cx = cy = 0.0
    A.update(S=S, S2=S2, sgx=sgx, sgy=sgy, boundary=boundary, outer=outer, centroid=(cx, cy))
    T['corner'] = time.perf_counter() - t0
    return A


def bilin(arr, x, y):
    """Bilinear sample; (x,y) continuous coords, pixel centres at +0.5."""
    H, W = arr.shape
    fx = min(max(x - 0.5, 0.0), W - 1.0)
    fy = min(max(y - 0.5, 0.0), H - 1.0)
    x0 = int(fx)
    y0 = int(fy)
    x1 = min(x0 + 1, W - 1)
    y1 = min(y0 + 1, H - 1)
    tx = fx - x0
    ty = fy - y0
    a = arr[y0, x0] * (1 - tx) + arr[y0, x1] * tx
    b = arr[y1, x0] * (1 - tx) + arr[y1, x1] * tx
    return float(a * (1 - ty) + b * ty)


# --------------------------------------------------------------------------
# Stage 4/5: seeds
# --------------------------------------------------------------------------
def corner_raw(A, P, x, y):
    """Paint fraction in the disk (min over the two radii)."""
    c = bilin(A['S'], x, y)
    if A['S2'] is not None:
        c = min(c, bilin(A['S2'], x, y))
    return c


def corner_term(A, P, x, y):
    lo = 0.5 + P['corner_dead']
    return min(max((corner_raw(A, P, x, y) - lo) / (P['corner_sat'] - lo), 0.0), 1.0)


def find_seeds(A, P, seed):
    L = A['L']
    ys, xs = np.nonzero(A['boundary'])
    perim = len(xs) / L
    if len(xs) == 0:
        return [], perim, []
    ax, ay = A['centroid'] if P['anchor'] == 'centroid' else (0.0, 0.0)
    cell = P['prio_cell'] * L
    key = hash_ints(seed, 0x5EED)
    cache = {}
    cands = []
    corner_pts = []
    rad2 = (0.6 * P['corner_r'] * L) ** 2
    lo = 0.5 + P['corner_dead']

    def refine(x, y):
        """Mean-shift to the sub-pixel apex of a corner (stable under pixel flips)."""
        for _ in range(4):
            sw = sx = sy = 0.0
            for px, py, cr in corner_pts:
                if (px - x) ** 2 + (py - y) ** 2 <= rad2:
                    w_ = (cr - lo) ** 4
                    sw += w_; sx += w_ * px; sy += w_ * py
            if sw <= 0:
                break
            x, y = sx / sw, sy / sw
        gx, gy = bilin(A['sgx'], x, y), bilin(A['sgy'], x, y)
        n = math.hypot(gx, gy)
        if n < 1e-9:
            return None
        return x, y, gx / n, gy / n
    for i, j in zip(ys.tolist(), xs.tolist()):
        gx = A['sgx'][i, j]
        gy = A['sgy'][i, j]
        n = math.hypot(gx, gy)
        if n < 1e-4:
            gx = A['gx'][i, j]
            gy = A['gy'][i, j]
            n = math.hypot(gx, gy)
            if n < 1e-6:
                continue
        gx /= n
        gy /= n
        # sub-pixel snap of the pixel centre onto the alpha=0.5 contour
        d = min(max(A['alpha'][i, j] - 0.5, 0.0), 0.5)
        x = j + 0.5 - gx * d
        y = i + 0.5 - gy * d
        c = corner_term(A, P, x, y)
        o = 1.0 if A['outer'][i, j] else 0.0
        # convex paint corners (score well below 0.5) are stress-free: no seeds there
        pen = min(max((bilin(A['S'], x, y) - P['convex_lo']) / (0.45 - P['convex_lo']), 0.0), 1.0)
        w = P['w_corner'] * c ** P['corner_bias'] + (P['w_edge'] + P['w_outer'] * o) * pen
        if w <= 1e-6:
            continue
        u = vnoise2(key, (x - ax) / cell, (y - ay) / cell, cache)
        k = -math.log(max(u, 1e-12)) / w
        cands.append((k, i, j, x, y, gx, gy, c, o))
        if c >= 0.5:
            corner_pts.append((x, y, corner_raw(A, P, x, y)))
    cands.sort(key=lambda t: (t[0], t[1], t[2]))
    n_target = max(1, int(round(P['density'] * perim)))
    dmin2 = (P['seed_spacing'] * L) ** 2
    seeds = []
    for k, i, j, x, y, gx, gy, c, o in cands:
        if len(seeds) >= n_target:
            break
        if c >= 0.5:
            x, y, gx, gy = refine(x, y) or (x, y, gx, gy)
        if all((x - s['x']) ** 2 + (y - s['y']) ** 2 >= dmin2 for s in seeds):
            seeds.append(dict(x=x, y=y, gx=gx, gy=gy, corner=c, outer=o, key=k,
                              ax=ax, ay=ay))
    return seeds, perim, cands


# --------------------------------------------------------------------------
# Stage 6: directed growth
# --------------------------------------------------------------------------
class SegStore:
    def __init__(self, cell):
        self.cell = cell
        self.grid = {}
        self.segs = []

    def add(self, cid, k, x0, y0, x1, y1):
        idx = len(self.segs)
        self.segs.append((x0, y0, x1, y1, cid, k))
        c = self.cell
        for key in {(int(x0 // c), int(y0 // c)), (int(x1 // c), int(y1 // c))}:
            self.grid.setdefault(key, []).append(idx)

    def nearest(self, x, y, R, excl=None):
        c = self.cell
        cx, cy = int(x // c), int(y // c)
        best = None
        bd = R
        for gy_ in (cy - 1, cy, cy + 1):
            for gx_ in (cx - 1, cx, cx + 1):
                for idx in self.grid.get((gx_, gy_), ()):
                    x0, y0, x1, y1, cid, k = self.segs[idx]
                    if excl is not None and cid == excl[0] and abs(k - excl[1]) < excl[2]:
                        continue
                    dx, dy = x1 - x0, y1 - y0
                    den = dx * dx + dy * dy
                    u = 0.0 if den == 0 else min(1.0, max(0.0, ((x - x0) * dx + (y - y0) * dy) / den))
                    qx, qy = x0 + u * dx, y0 + u * dy
                    d = math.hypot(x - qx, y - qy)
                    if d < bd:
                        bd = d
                        best = (d, qx, qy, cid, k, u)
        return best


def build_graph(A, P, seed, timings=None):
    T = timings if timings is not None else {}
    L = A['L']
    W, H = A['W'], A['H']
    t0 = time.perf_counter()
    seeds, perim, cands = find_seeds(A, P, seed)
    T['seeds'] = time.perf_counter() - t0
    t0 = time.perf_counter()

    step = P['step'] * L
    max_turn = math.radians(P['max_turn'])
    root_zone = P['root_zone'] * L
    edge_zone = P['edge_zone'] * L
    sense = P['sense'] * L
    eps = max(P['eps'] * L, 0.6 * step)
    store = SegStore(sense)
    cracks = []
    state = dict(total=0.0, nverts=0)
    budget_total = P['coverage'] * L
    sd_a, gx_a, gy_a = A['sd'], A['gx'], A['gy']
    excl_k = int(math.ceil(4 * sense / step))

    def grad(x, y):
        gx = bilin(gx_a, x, y)
        gy = bilin(gy_a, x, y)
        n = math.hypot(gx, gy)
        return (gx / n, gy / n) if n > 1e-9 else (0.0, 0.0)

    def grow(x, y, theta0, budget, key, parent, pk, depth, is_root):
        rng = SplitMix64(hash_ints(key, 7))
        k1, k2 = hash_ints(key, 1), hash_ints(key, 2)
        l1, l2 = P['curv_len'] * L, P['rough_len'] * L
        n10, n20 = noise1(k1, 0.0), noise1(k2, 0.0)
        tb = theta0
        if is_root:  # start slightly outside the paint so the cut reaches the hole
            x -= 1.5 * math.cos(theta0)
            y -= 1.5 * math.sin(theta0)
        xs, ys, ss = [x], [y], [0.0]
        s = 0.0
        end = END_TIP
        junction = None
        branches = []
        last_branch = -1e9
        near_s = 0.0
        escaped = not is_root
        excl = (parent, pk, excl_k) if parent is not None else None
        p_branch = P['branch_rate'] * P['step']
        while True:
            if s >= budget or state['nverts'] + len(xs) >= P['max_vertices'] or len(xs) > 4000:
                break
            off = (P['curvature'] * (noise1(k1, s / l1) - n10)
                   + P['roughness'] * (noise1(k2, s / l2) - n20))
            th = tb + off
            dx, dy = math.cos(th), math.sin(th)
            sd = bilin(sd_a, x, y)
            gx, gy = grad(x, y)
            dg = dx * gx + dy * gy
            if is_root and s < root_zone:
                if dg < 0.3:       # must move away from its own root edge
                    delta = wrap_angle(math.atan2(gy, gx) - th)
                    tb += max(-2 * max_turn, min(2 * max_turn, delta))
            elif sd >= edge_zone:
                escaped = True
                near_s = 0.0
            elif escaped or s > 2.5 * edge_zone:
                # (not before the crack has left the edge zone of its own root edge once,
                #  otherwise it curls straight back into the edge it came from)
                # approaching (or running along) an edge: turn to hit it at 90 deg.  The
                # longer it lingers next to an edge, the harder it turns in (no edge-hugging).
                near_s += step
                urg = min(1.0, near_s / (P['hug_limit'] * L))
                if dg < 0.15 + 0.6 * urg:
                    delta = wrap_angle(math.atan2(-gy, -gx) - th)
                    gain = max(1.0 - max(sd, 0.0) / edge_zone, urg) * (1.0 + urg)
                    tb += max(-max_turn, min(max_turn, delta)) * gain
            hit = store.nearest(x, y, sense, excl)
            if hit is not None:
                d, qx, qy, hc, hk, hu = hit
                if d < eps and s > 0:
                    xs.append(qx); ys.append(qy); s += d; ss.append(s)
                    end = END_JUNCTION
                    junction = (hc, hk, hu)
                    break
                nx, ny = (qx - x) / max(d, 1e-9), (qy - y) / max(d, 1e-9)
                if dx * nx + dy * ny > 0.1:
                    delta = wrap_angle(math.atan2(ny, nx) - th)
                    tb += max(-1.5 * max_turn, min(1.5 * max_turn, delta)) * (1.0 - d / sense)
            th = tb + off
            dx, dy = math.cos(th), math.sin(th)
            nx_, ny_ = x + dx * step, y + dy * step
            if nx_ < 0 or ny_ < 0 or nx_ > W or ny_ > H:
                nx_ = min(max(nx_, 0.0), float(W)); ny_ = min(max(ny_, 0.0), float(H))
                d = math.hypot(nx_ - x, ny_ - y)
                xs.append(nx_); ys.append(ny_); s += d; ss.append(s)
                end = END_FRAME
                break
            sd2 = bilin(sd_a, nx_, ny_)
            if sd2 < 0 and not (is_root and s < 3 * step):
                f = sd / (sd - sd2) if sd > 0 else 0.0
                d = f * step + 1.0   # snap to the edge, overshoot by 1 px
                xs.append(x + dx * d); ys.append(y + dy * d); s += d; ss.append(s)
                end = END_EDGE
                break
            x, y = nx_, ny_
            s += step
            xs.append(x); ys.append(y); ss.append(s)
            # one PRNG draw per step, unconditionally (keeps streams in sync)
            r = rng.uniform()
            if (r < p_branch and depth < P['max_depth'] and s > P['branch_min_s'] * L
                    and s - last_branch > P['branch_gap'] * L and sd2 > 0.5 * edge_zone):
                branches.append((len(xs) - 1, th))
                last_branch = s
        return dict(xs=xs, ys=ys, ss=ss, end=end, junction=junction, branches=branches,
                    parent=parent, pk=pk, depth=depth, key=key)

    def junction_time(c):
        hc, hk, hu = c['junction']
        tt = cracks[hc]['t']
        return tt[hk] + (tt[hk + 1] - tt[hk]) * hu

    def finalise(c, t_start, wf):
        """Fix timeline + width profile, register segments, then grow children."""
        cid = len(cracks)
        c['id'] = cid
        length = c['ss'][-1]
        if c['end'] == END_JUNCTION:  # causality: never arrive before the target exists
            t_start = max(t_start, junction_time(c) - length)
        c['t'] = [t_start + s for s in c['ss']]
        kw = hash_ints(c['key'], 3)
        prof = []
        for s in c['ss']:
            p = (max(0.0, 1.0 - s / length) ** P['taper_pow']) if c['end'] == END_TIP else 1.0
            p *= 1.0 - P['width_noise'] * 0.5 * (1.0 + noise1(kw, s / (0.03 * L)))
            prof.append(wf * min(max(p, 0.0), 1.0))
        c['w'] = prof
        cracks.append(c)
        state['total'] += length
        state['nverts'] += len(c['xs'])
        for k in range(len(c['xs']) - 1):
            store.add(cid, k, c['xs'][k], c['ys'][k], c['xs'][k + 1], c['ys'][k + 1])
        for bi, (k, th) in enumerate(c['branches']):
            if state['total'] >= budget_total:
                break
            ckey = hash_ints(c['key'], 100 + bi)
            r = SplitMix64(ckey)
            side = 1.0 if r.uniform() < 0.5 else -1.0
            ang = math.radians(P['branch_angle_min'] + r.uniform()
                               * (P['branch_angle_max'] - P['branch_angle_min']))
            through = r.uniform() < P['branch_through']
            ln = P['len_min'] * (P['len_max'] / P['len_min']) ** r.uniform() * P['branch_len']
            budget = (P['max_len'] if through else ln) * L
            ch = grow(c['xs'][k], c['ys'][k], th + side * ang, budget, ckey, cid, k,
                      c['depth'] + 1, False)
            if ch['ss'][-1] < P['min_keep'] * L:
                continue
            finalise(ch, c['t'][k], P['branch_width'] * c['w'][k])

    seed_info = []
    # key cells = cells of the priority lattice shifted by half a cell: edge seeds sit at
    # maxima of the value noise, i.e. near lattice points = near the centres of these cells
    q = P['prio_cell'] * L
    used_cells = {}
    for rank, sdd in enumerate(seeds):
        info = dict(x=sdd['x'], y=sdd['y'], corner=sdd['corner'], outer=sdd['outer'],
                    rank=rank, status='ok')
        seed_info.append(info)
        # per-crack stream keyed by the quantised seed position (not by rank)
        cell = (math.floor((sdd['x'] - sdd['ax']) / q + 0.5), math.floor((sdd['y'] - sdd['ay']) / q + 0.5))
        dup = used_cells.get(cell, 0)
        used_cells[cell] = dup + 1
        ckey = hash_ints(seed, 0xC0DE, cell[0], cell[1], dup)
        r = SplitMix64(ckey)
        jit = math.radians(P['spread'] + (P['corner_fan'] - P['spread']) * sdd['corner'])
        theta0 = math.atan2(sdd['gy'], sdd['gx']) + (r.uniform() * 2 - 1) * jit
        through = r.uniform() < P['through_prob'] or rank == 0
        ln = P['len_min'] * (P['len_max'] / P['len_min']) ** r.uniform()
        t_start = 0.0 if rank == 0 else r.uniform() * P['stagger'] * 0.25 * L
        info['theta'] = theta0
        if state['total'] >= budget_total:
            info['status'] = 'budget'
            continue
        if store.nearest(sdd['x'], sdd['y'], sense) is not None:
            info['status'] = 'preempted'
            continue
        c = grow(sdd['x'], sdd['y'], theta0, (P['max_len'] if through else ln) * L, ckey,
                 None, 0, 0, True)
        if c['ss'][-1] < P['min_keep'] * L:
            info['status'] = 'too_short'
            continue
        finalise(c, t_start, 1.0)

    tmax = max((c['t'][-1] for c in cracks), default=1.0) or 1.0
    out = []
    for c in cracks:
        out.append(dict(id=c['id'], parent=-1 if c['parent'] is None else c['parent'],
                        pk=c['pk'], depth=c['depth'], end=c['end'], junction=c['junction'],
                        x=[v / L for v in c['xs']], y=[v / L for v in c['ys']],
                        t=[v / tmax for v in c['t']], w=c['w'], length=c['ss'][-1] / L))
    T['growth'] = time.perf_counter() - t0
    return dict(cracks=out, seeds=seed_info, perimeter=perim, n_candidates=len(cands),
                W=W, H=H, L=L)


def graph_bytes(G):
    b = bytearray()
    for c in G['cracks']:
        b += struct.pack('<iiiii', c['id'], c['parent'], c['depth'], c['end'], len(c['x']))
        for x, y, t, w in zip(c['x'], c['y'], c['t'], c['w']):
            b += struct.pack('<dddd', x, y, t, w)
    return bytes(b)


def graph_hash(G):
    return hashlib.sha256(graph_bytes(G)).hexdigest()


def graph_stats(G):
    cr = G['cracks']
    ends = {}
    for c in cr:
        ends[END_NAMES[c['end']]] = ends.get(END_NAMES[c['end']], 0) + 1
    return dict(seeds=len(G['seeds']), cracks=len(cr),
                main=sum(1 for c in cr if c['depth'] == 0),
                branches=sum(1 for c in cr if c['depth'] > 0),
                vertices=sum(len(c['x']) for c in cr),
                total_length=round(sum(c['length'] for c in cr), 4),
                longest=round(max((c['length'] for c in cr), default=0.0), 4),
                ends=ends, perimeter=round(G['perimeter'], 3))


def check_causality(G):
    """Children never start before the parent reaches the branch point; a crack
    never arrives at a T-junction before the target crack exists there."""
    bad = 0
    cr = G['cracks']
    for c in cr:
        if c['parent'] >= 0 and c['t'][0] < cr[c['parent']]['t'][c['pk']] - 1e-12:
            bad += 1
        if c['end'] == END_JUNCTION:
            hc, hk, hu = c['junction']
            tt = cr[hc]['t']
            if c['t'][-1] < tt[hk] + (tt[hk + 1] - tt[hk]) * hu - 1e-9:
                bad += 1
        if any(b < a for a, b in zip(c['t'], c['t'][1:])):
            bad += 1
    return bad


# --------------------------------------------------------------------------
# Stage 7: raster
# --------------------------------------------------------------------------
def raster_cracks(G, W, H, P, growth=1.0):
    Lo = float(max(W, H))
    cov = np.zeros((H, W), np.float32)
    tau = P['tip_tau']
    geff = growth * (1.0 + tau)
    rfull = 0.5 * P['width'] * Lo
    for c in G['cracks']:
        n = len(c['x'])
        for k in range(n - 1):
            t0, t1 = c['t'][k], c['t'][k + 1]
            if t0 >= geff:
                break
            x0, y0, x1, y1 = c['x'][k] * Lo, c['y'][k] * Lo, c['x'][k + 1] * Lo, c['y'][k + 1] * Lo
            r0 = rfull * c['w'][k] * min(1.0, (geff - t0) / tau) ** 0.75
            r1 = rfull * c['w'][k + 1]
            if t1 > geff:
                f = (geff - t0) / (t1 - t0)
                x1, y1 = x0 + (x1 - x0) * f, y0 + (y1 - y0) * f
                r1 = 0.0
            else:
                r1 *= min(1.0, (geff - t1) / tau) ** 0.75
            rm = max(r0, r1) + 1.5
            ix0, ix1 = max(0, int(min(x0, x1) - rm)), min(W, int(max(x0, x1) + rm) + 1)
            iy0, iy1 = max(0, int(min(y0, y1) - rm)), min(H, int(max(y0, y1) + rm) + 1)
            if ix0 >= ix1 or iy0 >= iy1:
                continue
            px = np.arange(ix0, ix1, dtype=np.float32)[None, :] + 0.5
            py = np.arange(iy0, iy1, dtype=np.float32)[:, None] + 0.5
            dx, dy = x1 - x0, y1 - y0
            den = dx * dx + dy * dy
            h = np.clip(((px - x0) * dx + (py - y0) * dy) / den, 0, 1) if den > 0 else 0.0
            dist = np.hypot(px - (x0 + h * dx), py - (y0 + h * dy))
            r = r0 + (r1 - r0) * h
            cv = np.clip(r - dist + 0.5, 0, 1) * np.clip(r * 2.0, 0, 1)
            np.maximum(cov[iy0:iy1, ix0:ix1], cv, out=cov[iy0:iy1, ix0:ix1])
    return cov


WALL = np.array([233, 228, 216], np.float32)
PAINT = np.array([176, 32, 30], np.float32)


def composite(alpha, cov):
    a = (alpha * (1.0 - cov))[..., None]
    return Image.fromarray(np.clip(WALL * (1 - a) + PAINT * a + 0.5, 0, 255).astype(np.uint8))


def render(alpha_src, G, P, growth=1.0):
    H, W = alpha_src.shape
    return composite(alpha_src, raster_cracks(G, W, H, P, growth))


def run(alpha_src, P, seed, shift=(0.0, 0.0), timings=None):
    A = analyse(alpha_src, P, shift, timings)
    G = build_graph(A, P, seed, timings)
    return A, G


# --------------------------------------------------------------------------
# Debug drawing
# --------------------------------------------------------------------------
def heat(v):
    stops = [(0.0, (30, 40, 140)), (0.35, (40, 160, 200)), (0.6, (240, 220, 60)), (1.0, (220, 30, 30))]
    v = min(max(v, 0.0), 1.0)
    for (a, ca), (b, cb) in zip(stops, stops[1:]):
        if v <= b:
            f = (v - a) / (b - a)
            return tuple(int(ca[i] + (cb[i] - ca[i]) * f) for i in range(3))
    return stops[-1][1]


def mask_canvas(A, scale=1.5, lo=70, hi=200):
    g = np.where(A['mask'], hi, lo).astype(np.uint8)
    im = Image.fromarray(g).convert('RGB')
    return im.resize((int(A['W'] * scale), int(A['H'] * scale)), Image.NEAREST)


def draw_graph(im, G, scale, color=None, width=2, shift=(0, 0)):
    d = ImageDraw.Draw(im)
    Ls = G['L'] * scale
    for c in G['cracks']:
        for k in range(len(c['x']) - 1):
            col = color if color is not None else heat(0.5 * (c['t'][k] + c['t'][k + 1]))
            d.line([((c['x'][k] - shift[0]) * Ls, (c['y'][k] - shift[1]) * Ls),
                    ((c['x'][k + 1] - shift[0]) * Ls, (c['y'][k + 1] - shift[1]) * Ls)],
                   fill=col, width=width)
    return im


def debug_images(A, G, P, out, prefix):
    sc = 1.5
    Image.fromarray(np.where(A['mask'], 255, 0).astype(np.uint8)).save(f'{out}/{prefix}_mask.png')
    sd = A['sd']
    m = max(1.0, float(np.abs(sd).max()))
    v = np.clip(sd / (0.12 * A['L']), -1, 1)
    rgb = np.zeros(sd.shape + (3,), np.float32)
    pos = np.clip(v, 0, 1)[..., None]
    neg = np.clip(-v, 0, 1)[..., None]
    rgb = 245 - pos * np.array([20, 120, 215]) - neg * np.array([200, 130, 30])
    iso = (np.abs(((sd / (0.01 * A['L'])) % 1.0) - 0.5) > 0.44)
    rgb[iso] *= 0.8
    rgb[np.abs(sd) < 0.8] = 0
    Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)).save(f'{out}/{prefix}_sdf.png')
    # corner score on boundary
    im = mask_canvas(A, sc, 40, 110)
    d = ImageDraw.Draw(im)
    ys, xs = np.nonzero(A['boundary'])
    for i, j in zip(ys.tolist(), xs.tolist()):
        c = corner_term(A, P, j + 0.5, i + 0.5)
        col = (0, 200, 90) if (A['outer'][i, j] and c < 0.05) else heat(c)
        r = 1.2 + 3.0 * c
        d.ellipse([(j + .5) * sc - r, (i + .5) * sc - r, (j + .5) * sc + r, (i + .5) * sc + r], fill=col)
    im.save(f'{out}/{prefix}_corner.png')
    # seeds
    im = mask_canvas(A, sc)
    draw_graph(im, G, sc, color=(120, 120, 120), width=1)
    d = ImageDraw.Draw(im)
    for s in G['seeds']:
        x, y = s['x'] * sc, s['y'] * sc
        col = {'ok': (255, 230, 0)}.get(s['status'], (90, 160, 255))
        ex, ey = x + 40 * math.cos(s['theta']), y + 40 * math.sin(s['theta'])
        d.line([(x, y), (ex, ey)], fill=col, width=3)
        d.ellipse([x - 5, y - 5, x + 5, y + 5], fill=col, outline=(0, 0, 0))
        d.text((x + 7, y - 16), f"{s['rank']}" + ('' if s['status'] == 'ok' else ' ' + s['status']),
               fill=(0, 0, 0))
    im.save(f'{out}/{prefix}_seeds.png')
    im = mask_canvas(A, sc, 40, 120)
    draw_graph(im, G, sc, width=3)
    im.save(f'{out}/{prefix}_birth.png')


def sheet(tiles, cols, labels=None, pad=6, bg=(30, 30, 30)):
    w, h = tiles[0].size
    rows = (len(tiles) + cols - 1) // cols
    im = Image.new('RGB', (cols * w + (cols + 1) * pad, rows * h + (rows + 1) * pad), bg)
    d = ImageDraw.Draw(im)
    f = ImageFont.truetype(FONTS['sans'], 16)
    for n, t in enumerate(tiles):
        x, y = pad + (n % cols) * (w + pad), pad + (n // cols) * (h + pad)
        im.paste(t, (x, y))
        if labels:
            d.text((x + 6, y + 4), labels[n], fill=(20, 20, 20), font=f)
    return im


# --------------------------------------------------------------------------
# Graph comparison
# --------------------------------------------------------------------------
def graph_points(G, shift=(0.0, 0.0)):
    pts, segs = [], []
    for c in G['cracks']:
        p = np.stack([np.array(c['x']) - shift[0], np.array(c['y']) - shift[1]], 1)
        pts.append(p)
        segs.append(np.concatenate([p[:-1], p[1:]], 1))
    if not pts:
        return np.zeros((0, 2)), np.zeros((0, 4))
    return np.concatenate(pts), np.concatenate(segs)


def pt_seg_dist(P_, S_):
    if len(P_) == 0 or len(S_) == 0:
        return np.zeros(len(P_))
    a = S_[None, :, :2]
    d = S_[None, :, 2:] - a
    den = np.maximum((d ** 2).sum(-1), 1e-18)
    h = np.clip(((P_[:, None, :] - a) * d).sum(-1) / den, 0, 1)
    q = a + h[..., None] * d
    return np.sqrt(((P_[:, None, :] - q) ** 2).sum(-1)).min(1)


def compare_graphs(GA, GB, shift_b=(0.0, 0.0)):
    """Deviation in normalised units (fraction of long edge). shift_b is
    subtracted from B's coordinates before comparing."""
    pa, sa = graph_points(GA)
    pb, sb = graph_points(GB, shift_b)
    res = dict(cracks=(len(GA['cracks']), len(GB['cracks'])), vertices=(len(pa), len(pb)))
    same = (len(GA['cracks']) == len(GB['cracks'])
            and all(len(a['x']) == len(b['x']) and a['end'] == b['end'] and a['parent'] == b['parent']
                    for a, b in zip(GA['cracks'], GB['cracks'])))
    res['same_topology'] = bool(same)   # strict: identical vertex counts
    res['same_structure'] = bool(
        len(GA['cracks']) == len(GB['cracks'])
        and all(abs(len(a['x']) - len(b['x'])) <= 2 and a['end'] == b['end'] and a['parent'] == b['parent']
                and math.hypot(a['x'][0] - b['x'][0] + shift_b[0], a['y'][0] - b['y'][0] + shift_b[1]) < 0.005
                for a, b in zip(GA['cracks'], GB['cracks'])))
    if same and len(pa):
        res['max_vertex_dev'] = float(np.sqrt(((pa - pb) ** 2).sum(1)).max())
    if len(pa) == 0 or len(pb) == 0:
        res['empty'] = True
        return res
    dab = pt_seg_dist(pa, sb)
    dba = pt_seg_dist(pb, sa)
    alld = np.concatenate([dab, dba])
    res.update(hausdorff=float(alld.max()), mean=float(alld.mean()),
               p95=float(np.percentile(alld, 95)),
               frac_within_0p1pct=float((alld <= 0.001).mean()),
               frac_within_0p5pct=float((alld <= 0.005).mean()))
    ra = np.array([[c['x'][0], c['y'][0]] for c in GA['cracks'] if c['depth'] == 0])
    rb = np.array([[c['x'][0] - shift_b[0], c['y'][0] - shift_b[1]] for c in GB['cracks'] if c['depth'] == 0])
    if len(ra) and len(rb):
        dm = np.sqrt(((ra[:, None] - rb[None]) ** 2).sum(-1)).min(1)
        res['roots_matched_0p5pct'] = f'{int((dm <= 0.005).sum())}/{len(ra)}'
    return res


def fmt_cmp(r):
    keys = ['cracks', 'vertices', 'same_topology', 'same_structure', 'max_vertex_dev', 'hausdorff', 'mean', 'p95',
            'frac_within_0p1pct', 'frac_within_0p5pct', 'roots_matched_0p5pct']
    return ', '.join(f'{k}={r[k]:.5f}' if isinstance(r.get(k), float) else f'{k}={r[k]}'
                     for k in keys if k in r)


def overlay(A, GA, GB, shift_b=(0, 0), sc=1.5):
    im = mask_canvas(A, sc, 235, 205)
    draw_graph(im, GA, sc, color=(20, 60, 220), width=4)
    draw_graph(im, GB, sc, color=(230, 40, 30), width=2, shift=shift_b)
    return im


# --------------------------------------------------------------------------
# Experiments
# --------------------------------------------------------------------------
def crop_tile(im, frac=(0.15, 0.17, 0.85, 0.83), size=(784, 416)):
    W, H = im.size
    return im.crop((int(frac[0] * W), int(frac[1] * H), int(frac[2] * W), int(frac[3] * H))).resize(size, Image.LANCZOS)


def exp1(out, P, R):
    alpha = render_stencil(1920, 1080)
    tiles, labels, stats = [], [], []
    for seed in range(1, 9):
        A, G = run(alpha, P, seed)
        st = graph_stats(G)
        st['causality_violations'] = check_causality(G)
        stats.append(dict(seed=seed, **st))
        tiles.append(crop_tile(render(alpha, G, P)))
        labels.append(f'seed {seed}  cracks {st["cracks"]}  verts {st["vertices"]}  len {st["total_length"]:.2f}')
        print('E1', labels[-1], st['ends'], 'causality', st['causality_violations'])
        if seed == 1:
            debug_images(A, G, P, out, 'e1_debug')
            render(alpha, G, P).save(f'{out}/e1_hero_tram_seed1.png', optimize=True)
            gt = [crop_tile(render(alpha, G, P, g), size=(784, 416)) for g in (0.25, 0.5, 0.75, 1.0)]
            sheet(gt, 2, ['Growth 0.25', 'Growth 0.50', 'Growth 0.75', 'Growth 1.00']).save(
                f'{out}/e1_growth_seed1.png', optimize=True)
    sheet(tiles, 2, labels).save(f'{out}/e1_contact_tram_seeds1-8.png', optimize=True)
    R['E1'] = stats


def summarise(rows):
    """rows: list of compare_graphs results -> robust summary."""
    hd = [r['hausdorff'] for r in rows if 'hausdorff' in r]
    def allroots(r):
        a, b = r.get('roots_matched_0p5pct', '0/1').split('/')
        return a == b and r['cracks'][0] == r['cracks'][1]
    return dict(n=len(rows),
                bit_identical=sum(1 for r in rows if r.get('identical_hash')),
                same_structure=sum(1 for r in rows if r['same_structure']),
                all_roots_matched=sum(1 for r in rows if allroots(r)),
                hausdorff_median=float(np.median(hd)) if hd else None,
                hausdorff_max=float(max(hd)) if hd else None,
                p95_median=float(np.median([r['p95'] for r in rows if 'p95' in r])) if hd else None,
                mean_median=float(np.median([r['mean'] for r in rows if 'mean' in r])) if hd else None)


def fmt_sum(sm):
    return (f"n={sm['n']} bit-identical={sm['bit_identical']} same-structure={sm['same_structure']} "
            f"all-roots-matched={sm['all_roots_matched']} Hausdorff median={sm['hausdorff_median']:.5f} "
            f"max={sm['hausdorff_max']:.5f} p95(median)={sm['p95_median']:.5f} mean(median)={sm['mean_median']:.5f}")


def exp2(out, P, R, seed=1):
    res = {}
    native = {w: render_stencil(w, w * 9 // 16) for w in (480, 960, 1920, 3840)}
    ideal = {3840: native[3840], 1920: box_down(native[3840], 2), 960: box_down(native[3840], 4),
             480: box_down(native[3840], 8)}
    seeds = range(1, 9)
    keep = {}
    for al, quant in ((1024, 0), (512, 0), (480, 0), (480, 255)):
        Pa = dict(P, analysis_long=al, alpha_quant=quant)
        ref = {s: run(native[3840], Pa, s) for s in seeds}
        for name, src in (('ideal', ideal), ('native', native)):
            for w in (1920, 960, 480):
                rows = []
                for s in seeds:
                    A, G = run(src[w], Pa, s)
                    c = compare_graphs(ref[s][1], G)
                    c['identical_hash'] = graph_hash(G) == graph_hash(ref[s][1])
                    c['mask_pixels_differing'] = int((A['mask'] != ref[s][0]['mask']).sum())
                    rows.append(c)
                    if al == 480 and s == seed and (name, w) == ('ideal', 1920) and not quant:
                        alt = (src[w], G)
                    if al == 1024 and s == seed:
                        keep[(name, w)] = G
                        res[f'seed1_analysis1024_{name}_{w}_vs_3840'] = c
                sm = summarise(rows)
                sm['mask_pixels_differing'] = rows[0]['mask_pixels_differing']
                res[f'analysis{al}{"_quant8bit" if quant else ""}_{name}_{w}_vs_3840'] = sm
                print(f'E2 analysis={al} quant={quant} {name} {w} vs 3840:', fmt_sum(sm), 'maskdiff', sm['mask_pixels_differing'])
        if al == 1024:
            refA, refG = ref[seed]
    tiles = [overlay(refA, refG, keep[k]).resize((1024, 576), Image.LANCZOS)
             for k in (('ideal', 1920), ('ideal', 480), ('native', 1920), ('native', 480))]
    sheet(tiles, 2, ['blue 3840 / red 1920 (box-downsampled)', 'blue 3840 / red 480 (box-downsampled)',
                     'blue 3840 / red 1920 (re-rendered)', 'blue 3840 / red 480 (re-rendered)']).save(
        f'{out}/e2_resolution_overlay.png', optimize=True)
    # look check: same stencil + seed analysed at 1024 vs 480
    sheet([crop_tile(render(ideal[1920], keep[('ideal', 1920)], P)), crop_tile(render(alt[0], alt[1], P))], 2,
          ['analysis long edge 1024 (seed 1)', 'analysis long edge 480 (seed 1)']).save(
        f'{out}/e2_analysis_1024_vs_480.png', optimize=True)
    R['E2'] = res


def exp3(out, P, R, seed=1):
    master = render_stencil(3840, 2160)
    res = {}
    tiles, labels = [], []
    shifts = [(1.0, 0.0), (3.0, 2.0), (0.5, 0.0), (0.25, 0.25), (0.1, 0.0), (37.3, 11.6)]
    for anchor in ('centroid', 'origin'):
        Pa = dict(P, anchor=anchor)
        A0, G0 = run(master, Pa, seed)
        for sh in shifts:
            A1, G1 = run(master, Pa, seed, shift=sh)
            sn = (sh[0] / A0['L'], sh[1] / A0['L'])
            c = compare_graphs(G0, G1, shift_b=sn)
            res[f'seed1_{anchor}_shift_{sh[0]}_{sh[1]}'] = c
            print(f'E3 anchor={anchor} shift={sh}:', fmt_cmp(c))
            if sh in ((0.5, 0.0), (37.3, 11.6)):
                tiles.append(overlay(A0, G0, G1, sn).resize((1024, 576), Image.LANCZOS))
                labels.append(f'anchor={anchor} shift={sh} px (blue ref / red shifted, un-shifted)')
    # sweep: sub-pixel shifts x seeds -> how often does the structure change
    for name, Pv in (('default', P), ('binary_sdf', dict(P, subpixel_sdf=False)),
                     ('anchor_origin', dict(P, anchor='origin')),
                     ('no_steering', dict(P, edge_zone=1e-9, sense=P['eps']))):
        rows = []
        for s in range(1, 7):
            G0 = run(master, Pv, s)[1]
            for sh in ((0.125, 0.0), (0.25, 0.0), (0.5, 0.0), (0.75, 0.0), (0.3, 0.6), (0.0, 0.5)):
                rows.append(compare_graphs(G0, run(master, Pv, s, shift=sh)[1],
                                           shift_b=(sh[0] / 1024.0, sh[1] / 1024.0)))
        res[f'subpixel_sweep_{name}'] = summarise(rows)
        print(f'E3 sub-pixel sweep [{name}]:', fmt_sum(res[f'subpixel_sweep_{name}']))
    sheet(tiles, 2, labels).save(f'{out}/e3_shift_overlay.png', optimize=True)
    R['E3'] = res


def exp4(out, P, R, seed=1):
    W, H = 1920, 1080
    cases = [
        ('serif Tram', lambda: render_stencil(W, H, 'Tram', 'serif')),
        ('thin strokes (Inter Thin)', lambda: render_stencil(W, H, 'Tram', 'thin')),
        ('EXIT 12', lambda: render_stencil(W, H, 'EXIT 12', 'sans2')),
        ('Inter Black Tram', lambda: render_stencil(W, H, 'Tram', 'black')),
        ('plate, no text', lambda: render_stencil(W, H, '')),
        ('tiny plate', lambda: render_stencil(W, H, 'Tram', plate=(0.47, 0.48, 0.53, 0.52))),
        ('plate touching frame', lambda: render_stencil(W, H, 'Tram', plate=(-0.1, -0.1, 0.55, 0.5), radius=0)),
        ('positive text (letters are paint)', lambda: render_stencil(W, H, 'Tram', positive=True)),
        ('empty image', lambda: np.zeros((H, W), np.float32)),
        ('all paint', lambda: np.ones((H, W), np.float32)),
        ('all paint, frame_is_edge', lambda: np.ones((H, W), np.float32)),
        ('portrait 1080x1920', lambda: render_stencil(1080, 1920, 'Tram', plate=(0.1, 0.35, 0.9, 0.65))),
    ]
    res, tiles, labels = {}, [], []
    for name, fn in cases:
        Pc = dict(P, frame_is_edge=True) if 'frame_is_edge' in name else P
        t0 = time.perf_counter()
        try:
            alpha = fn()
            A, G = run(alpha, Pc, seed)
            st = graph_stats(G)
            st['seconds'] = round(time.perf_counter() - t0, 3)
            st['causality_violations'] = check_causality(G)
            st['status'] = 'ok'
            im = render(alpha, G, Pc)
            if im.size[0] < im.size[1]:
                im = im.rotate(90, expand=True)
            if name == 'tiny plate':
                im = im.crop((int(.44 * W), int(.4575 * H), int(.56 * W), int(.5425 * H)))
            tiles.append(im.resize((640, 360), Image.LANCZOS))
            if name.startswith('thin'):
                debug_images(A, G, Pc, out, 'e4_thin_debug')
                for suffix in ('mask', 'sdf', 'seeds', 'birth'):
                    os.remove(f'{out}/e4_thin_debug_{suffix}.png')
        except Exception as e:  # report, never hide
            st = dict(status=f'FAILED: {type(e).__name__}: {e}')
            tiles.append(Image.new('RGB', (640, 360), (120, 0, 0)))
        res[name] = st
        labels.append(name)
        print('E4', name, st)
    sheet(tiles, 3, labels).save(f'{out}/e4_variants.png', optimize=True)
    R['E4'] = res


def exp5(out, P, R):
    res = {}
    for label, (w, h) in (('1920x1080', (1920, 1080)), ('3840x2160', (3840, 2160))):
        alpha = render_stencil(w, h)
        acc = {}
        for seed in range(1, 6):
            T = {}
            A, G = run(alpha, P, seed, timings=T)
            t0 = time.perf_counter()
            raster_cracks(G, w, h, P)
            T['raster'] = time.perf_counter() - t0
            for k, v in T.items():
                acc.setdefault(k, []).append(v)
        res[label] = {k: round(1000 * float(np.median(v)), 1) for k, v in acc.items()}
        print('E5 timing ms', label, res[label])
    counts = []
    alpha = render_stencil(1920, 1080)
    for name, Pv in (('default', P), ('dense (density 6, coverage 6, branch_rate 4)',
                                      dict(P, density=6.0, coverage=6.0, branch_rate=4.0, seed_spacing=0.03))):
        rows = [graph_stats(run(alpha, Pv, s)[1]) for s in range(1, 33)]
        agg = {k: (min(r[k] for r in rows), float(np.mean([r[k] for r in rows])), max(r[k] for r in rows))
               for k in ('seeds', 'cracks', 'branches', 'vertices', 'total_length', 'longest')}
        counts.append(dict(config=name, seeds_tested=32, min_mean_max=agg))
        print('E5 counts', name, {k: tuple(round(x, 2) for x in v) for k, v in agg.items()})
    res['counts'] = counts
    R['E5'] = res


def exp6(out, P, R):
    alpha = render_stencil(1920, 1080)
    hs = []
    for _ in range(2):
        hs.append([graph_hash(run(alpha, P, s)[1]) for s in (1, 2, 3)])
    R['E6'] = dict(identical=hs[0] == hs[1], sha256_seed1=hs[0][0],
                   distinct_between_seeds=len(set(hs[0])) == 3)
    print('E6', R['E6'])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default='out')
    ap.add_argument('--only', default='', help='comma list, e.g. E1,E4')
    ap.add_argument('--set', action='append', default=[], help='override, e.g. --set width=0.004')
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    P = dict(DEFAULTS)
    for kv in a.set:
        k, v = kv.split('=')
        P[k] = type(DEFAULTS[k])(v) if not isinstance(DEFAULTS[k], bool) else v == 'True'
    R = {}
    rp = f'{a.out}/results.json'
    if os.path.exists(rp) and a.only:
        R = json.load(open(rp))
    exps = dict(E1=exp1, E2=exp2, E3=exp3, E4=exp4, E5=exp5, E6=exp6)
    for name, fn in exps.items():
        if a.only and name not in a.only.split(','):
            continue
        t0 = time.perf_counter()
        fn(a.out, P, R)
        print(f'--- {name} done in {time.perf_counter() - t0:.1f}s')
    R['defaults'] = DEFAULTS
    json.dump(R, open(rp, 'w'), indent=1)


if __name__ == '__main__':
    main()
