# Craquelure feasibility prototype: results

Prototype of the paint-crack geometry algorithm in Python (numpy, Pillow, scipy 1.18 for the exact EDT,
connected components and Gaussian blur). It tests the geometry only; the product engine will be Swift.

Run: `python3 crack_proto.py --out out/` (about 2.5 minutes for all experiments; `--only E1,E4` for a subset;
`--set width=0.004` to override a default). Numbers below are from the final run and are stored in
`out/results.json`.

Units: all lengths are fractions of the analysis long edge unless stated ("0.5 %" = 5.1 analysis px at
1024 = 9.6 px at 1920). Deviations between graphs are in the same normalised units.

## Short answers

- **Look:** plausible for the target. Sparse (6 to 9 cracks, 0.5 to 1.1 long-edge units of total length), roots
  at letter corners and on the plate border, gradual bends, rare branches, tapered free tips, ends on edges or
  earlier cracks. Not right yet: see "Known problems".
- **Resolution independence (E2):** never bit-identical. Equal to < 0.001 % only when every resolution is an exact
  integer box-downsample of the same image *and* the analysis size divides all of them. In the realistic case
  (host re-rasterises the text at proxy size) 1920 vs 3840 gives the same crack roots in 8/8 seeds with a median
  worst-vertex deviation of 0.15 % (max 1.1 %); at 960 and below single cracks jump (up to 8 to 10 %).
- **Stability under motion (E3):** an integer-pixel shift reproduces the graph to 1e-15. A sub-pixel shift keeps
  all roots in 26/36 cases, with median worst-vertex deviation 0.36 % and jumps up to 8.4 % when a seed or a
  termination flips. Per-frame re-analysis of moving text will therefore crawl and occasionally pop.
- **Determinism (E6):** same input + seed gives a byte-identical graph, in-process and across processes.
- **Size:** 136 to 277 vertices at defaults (mean 192); 369 to 569 for a deliberately dense setting.

## What was implemented

1. **Test stencils.** Plate = analytic antialiased rounded rectangle; text rendered by Pillow/FreeType at the
   target size with fractional position and font size, knocked out of the plate. Fonts: DejaVu Sans Bold (main),
   Liberation Serif Bold, Inter Thin, Inter Black, Liberation Sans Bold ("EXIT 12").
2. **Analysis space.** Long edge 1024. Downscale = exact area average (box, fractional weights); upscale
   (source smaller than 1024) = bilinear. Binarise at 0.5.
3. **SDF.** Exact EDT of the binary mask, inside positive, plus a sub-pixel correction from the soft alpha of
   the nearest pixel across the edge. Gradient taken from a Gaussian-blurred copy (sigma 1.5 px).
4. **Corner score.** Mean of the *soft* alpha over an antialiased disk, at two radii (1.5 % and 0.5 %), minimum
   of the two. Computed by FFT convolution.
5. **Seeding.** SplitMix64 (own implementation) for all hashing and streams. Candidates = boundary pixels,
   snapped to the alpha = 0.5 contour. Priority key = -ln(U) / weight, where U is a smooth 2-D value-noise field
   anchored at the paint centroid. Greedy pick in key order with a Poisson minimum spacing until
   `round(Density x perimeter)` seeds are found. Corner seeds are refined to a sub-pixel apex by mean shift.
6. **Growth.** Sequential, in seed-rank order, each crack followed depth-first by its branches. Fixed step.
   Heading = base heading + broad noise + fine noise, both smooth 1-D functions of arc length. Base heading is
   changed only by rate-limited steering (root zone, edge approach, crack approach). Terminations: edge
   (snapped), T-junction (snapped onto the other crack's segment), frame, budget (free tip). Per vertex:
   normalised position, birth time, width factor.
7. **Raster.** Per-segment distance to a variable-radius capsule, 1 px antialiasing, max-composited; cut out of
   the red paint over an off-white wall. Growth reveal uses the birth times with a moving tip taper.

## Final default parameters

| Parameter | Default | Meaning |
|---|---|---|
| `analysis_long` | 1024 px | analysis long edge |
| `threshold` | 0.5 | alpha binarisation |
| `sdf_blur` | 1.5 px | Gaussian sigma before taking the SDF gradient |
| `subpixel_sdf` | on | soft-alpha correction of the EDT (no measurable benefit, see E3) |
| `corner_r` | 1.5 % | disk radius of the corner score |
| `corner_r2` | 0.5 % | second disk radius; score = min of both |
| `corner_dead` | 0.03 | scores below 0.53 count as straight edge |
| `corner_sat` | 0.68 | score at which the corner term saturates at 1 (ideal 90 degree corner = 0.75) |
| `corner_bias` (CornerBias) | 2.0 | exponent on the corner term (little effect once saturated) |
| `w_corner` / `w_edge` / `w_outer` | 1.0 / 0.03 / 0.12 | seed weights: corner, any edge, extra for outer border |
| `convex_lo` | 0.38 | edge weights fade to 0 between score 0.45 and 0.38 (convex paint corners) |
| `prio_cell` | 5 % | lattice size of the smooth priority field (also the per-crack key cell) |
| `density` (Density) | 2.0 | seeds per unit of perimeter (perimeter / long edge) |
| `seed_spacing` | 6 % | minimum distance between seeds |
| `coverage` (Coverage) | 1.2 | cap on total crack length (x long edge) |
| `step` | 0.4 % | polyline step |
| `spread` (Spread) | +-15 deg | initial direction jitter on straight edges |
| `corner_fan` | +-40 deg | initial direction jitter at corners, about the bisector |
| `curvature` (Curvature) | 0.55 rad | amplitude of broad heading noise |
| `curv_len` | 10 % | lattice spacing of broad noise |
| `roughness` (Roughness) | 0.18 rad | amplitude of fine heading noise |
| `rough_len` | 1.4 % | lattice spacing of fine noise |
| `max_turn` | 7 deg/step | steering rate limit |
| `root_zone` | 2.5 % | arc length in which a crack must keep moving away from its root edge |
| `edge_zone` | 3 % | SDF distance below which it steers to meet the edge at 90 degrees |
| `hug_limit` | 4.5 % | arc length it may stay inside `edge_zone` before it is forced into the edge |
| `sense` | 2.5 % | distance at which another crack is sensed (steer toward 90 degrees) |
| `eps` | 0.5 % | distance at which it snaps onto another crack |
| `len_min` .. `len_max` | 3 % .. 14 % | short cracks, log-uniform |
| `through_prob` | 0.3 | probability a main crack runs until it hits something (rank 0 always does) |
| `max_len` | 0.6 | hard cap for such cracks |
| `min_keep` | 1.5 % | shorter cracks are discarded |
| `branch_rate` | 1.5 | expected branches per unit of crack length |
| `branch_min_s` / `branch_gap` | 3 % / 5 % | no branch near the root / between two branches |
| `branch_angle` | 25 .. 60 deg | either side |
| `branch_width` / `branch_len` | 0.6 / 0.7 | child width and length factors |
| `branch_through` | 0.2 | child probability of running until it hits something |
| `max_depth` | 2 | |
| `stagger` | 0.25 | main cracks start at random offsets up to 0.25 x 0.25 x long edge |
| `width` (Width) | 0.3 % | full crack width (5.8 px at 1920) |
| `taper_pow` | 0.8 | free-tip profile (1 - s/L)^p |
| `width_noise` | 0.25 | along-length width modulation depth |
| `tip_tau` | 0.08 | growth: tip taper duration in normalised time |
| `max_vertices` | 4096 | hard cap |
| `anchor` | centroid | origin of the priority field |
| `frame_is_edge` | off | treat the image frame as a paint edge |

## Deviations from the draft algorithm

Each item: what changed, and why.

1. **Upscaling uses bilinear, not area average.** With a 480 px source the 1024 analysis is an upscale; area
   average would give a blocky mask.
2. **Corner score uses the soft alpha and the minimum of two radii.** Soft alpha makes the score smooth under
   sub-pixel changes. The second radius stops thin strokes (narrower than r) from scoring as one long corner.
3. **Corner term saturates** at score 0.68 instead of rising linearly to 0.75. Before this, the same corner
   scored 0.73 to 0.92 depending on sub-pixel position and source resolution, and seed ranks swapped.
4. **Convex paint corners get no seeds** (edge and outer weights fade out below score 0.45). Otherwise the
   first-ranked crack regularly started at the plate's rounded corner, which looks wrong.
5. **Seed selection uses a smooth priority field, not PRNG draws over the boundary list.** Drawing by index
   into the boundary list re-seeds everything when a single pixel flips. With a smooth field the choice is a
   continuous function of position and only near-ties flip.
6. **Priority field anchored at the paint centroid.** Area averaging preserves the centroid exactly, so the
   field moves with the stencil. With the image origin as anchor, a 37 px shift changed all 8 roots; with the
   centroid, 7 of 8 survived.
7. **Corner seeds are refined to a sub-pixel apex (mean shift, radius 0.6 r), and the bisector is read there.**
   Before this, the start direction of a corner crack varied by about 3.5 degrees per pixel of apex error.
   Initial direction = gradient of the disk-averaged alpha, which is the edge normal on straight edges and the
   bisector at corners; the SDF gradient is ill-defined exactly at a corner.
8. **Per-crack random stream is keyed by the seed's lattice cell, not by its rank.** A rank change would
   otherwise alter every later crack. Cells are offset half a cell from the priority lattice: edge seeds sit at
   maxima of the value noise, which are at lattice points, and with aligned cells they sat exactly on key-cell
   boundaries (direction jumps of 25 degrees under a 0.25 px shift).
9. **One PRNG draw per step, unconditionally, for branching.** Conditional draws desynchronise the stream when
   a continuous quantity crosses a threshold.
10. **Heading is base + bounded noise offset, not accumulated random turning.** Accumulating turns gives
    spirals and loops; a bounded offset keeps the general direction and still bends gradually.
11. **Sequential growth instead of simultaneous.** Simpler, deterministic, and removing a low-rank crack cannot
    change higher-rank ones. Cost: time causality has to be repaired afterwards (next item).
12. **Start delay for cracks that end in a T-junction.** A crack's start time is pushed back so that it never
    arrives before the target crack exists at the junction. Children start at the parent's time at the branch
    point or later. Verified by `check_causality`: 0 violations in every run.
13. **Start stagger for main cracks** (addition). Without it all cracks start at Growth = 0 together.
14. **Edge steering is disabled until the crack has left the edge zone of its own root edge once** (or has run
    7.5 %). Without this, cracks curled straight back into the edge they started from.
15. **Anti-hugging rule** (`hug_limit`). A crack that stays inside the edge zone is turned into the edge with
    rising strength. Added after a crack orbited the bowl of the "a".
16. **Seeds whose root lies within `sense` of an existing crack are skipped;** cracks shorter than `min_keep`
    are discarded.
17. **The roots start 1.5 px outside the paint and edge ends overshoot by 1 px,** so the cut-out leaves no
    paint sliver at either end.
18. **Coverage is a cap, not a target.** At defaults the total length is 0.51 to 1.06 and the cap of 1.2 was
    never reached; Density and the length distribution set the amount.
19. **No self-intersection test.** Bounded heading noise made it unnecessary in all runs; not proven.

## Experiments

### E1: look, "Tram" heavy sans, seeds 1 to 8

| Seed | Cracks (main + branch) | Vertices | Total length | Longest | Ends |
|---|---|---|---|---|---|
| 1 | 8 + 1 | 178 | 0.67 | 0.13 | 2 edge, 6 tip, 1 junction |
| 2 | 8 + 0 | 199 | 0.76 | 0.19 | 3 edge, 5 tip |
| 3 | 7 + 1 | 159 | 0.60 | 0.11 | 3 edge, 4 tip, 1 junction |
| 4 | 8 + 1 | 184 | 0.70 | 0.14 | 2 edge, 7 tip |
| 5 | 7 + 0 | 211 | 0.81 | 0.24 | 4 edge, 3 tip |
| 6 | 6 + 0 | 214 | 0.83 | 0.25 | 4 edge, 2 tip |
| 7 | 6 + 1 | 177 | 0.67 | 0.17 | 4 edge, 3 junction |
| 8 | 7 + 0 | 186 | 0.71 | 0.20 | 3 edge, 3 tip, 1 junction |

Growth reveal at 0.25 / 0.5 / 0.75 / 1.0 reads as propagation; no branch appears before its parent
(`e1_growth_seed1.png`, plus the automatic causality check).

### E2: resolution independence

Reference = graph from the 3840 x 2160 render. "Box" = the other resolution is an exact box-downsample of the
3840 image. "Re-rendered" = the stencil is rasterised again by FreeType at that size (what a host does at
proxy resolution). 8 seeds per row. Hausdorff = worst distance from any vertex of one graph to the other
graph's polylines.

| Analysis | Source | Same structure | All roots within 0.5 % | Hausdorff median | Hausdorff max | Mask px differing |
|---|---|---|---|---|---|---|
| 1024 | 1920 box | 8/8 | 8/8 | 0.09 % | 0.45 % | 3 |
| 1024 | 960 box (upscaled) | 6/8 | 8/8 | 0.16 % | 0.43 % | 698 |
| 1024 | 480 box (upscaled) | 2/8 | 3/8 | 6.4 % | 12.9 % | 941 |
| 1024 | 1920 re-rendered | 5/8 | 8/8 | 0.15 % | 1.1 % | 258 |
| 1024 | 960 re-rendered | 1/8 | 5/8 | 1.7 % | 8.3 % | 1206 |
| 1024 | 480 re-rendered | 1/8 | 4/8 | 3.7 % | 9.8 % | 2246 |
| 512 | 1920 box | 3/8 | 7/8 | 0.29 % | 4.3 % | 1 |
| 512 | 480 box | 1/8 | 4/8 | 3.6 % | 11.3 % | 27 |
| 512 | 1920 re-rendered | 1/8 | 4/8 | 3.1 % | 13.0 % | 108 |
| 480 | 1920 / 960 / 480 box | 8/8 | 8/8 | < 0.001 % | < 0.001 % | 0 |
| 480 | 1920 re-rendered | 0/8 | 3/8 | 9.1 % | 12.2 % | 68 |
| 480 | 480 re-rendered | 0/8 | 4/8 | 4.0 % | 10.7 % | 331 |

Findings:

- **Bit-identical across resolutions: 0 of all comparisons.**
- With analysis 480 every source is an integer multiple (8, 4, 2, 1), box filters nest exactly, the masks are
  identical and the graphs agree to float rounding. This is the only configuration that reproduces.
- Rounding the analysis alpha to 8 bit did not produce bit identity (it made it slightly worse, up to 0.011 %),
  because rounding boundaries are themselves sensitive to float noise.
- A lower analysis resolution is *more* sensitive to re-rasterisation, not less: at 480, 1920-vs-3840
  re-rendered keeps all roots in only 3/8 seeds, against 8/8 at 1024.
- Upscaling a 480 px proxy to 1024 gives a different mask (941 px) and largely different cracks.
- The differences are local: usually one crack takes another route or one seed is replaced
  (`e2_resolution_overlay.png`).

### E3: stability under a small shift

The shift is produced by resampling the 3840 master with an offset (exact area integration), so this is the
optimistic case: no re-rasterisation.

Seed 1, centroid anchor:

| Shift (analysis px) | Same structure | Hausdorff | Mean | Roots matched |
|---|---|---|---|---|
| (1, 0) | yes | 7e-16 | 0 | 8/8 |
| (3, 2) | yes | 1e-15 | 0 | 8/8 |
| (0.5, 0) | yes | 0.17 % | 0.07 % | 8/8 |
| (0.25, 0.25) | no | 2.6 % | 0.27 % | 8/8 |
| (0.1, 0) | no | 0.12 % | 0.02 % | 8/8 |
| (37.3, 11.6) | no | 6.2 % | 0.95 % | 7/8 |

Sweep: 6 seeds x 6 sub-pixel shifts = 36 comparisons.

| Variant | Same structure | All roots matched | Hausdorff median | Hausdorff max | Mean dev. (median) |
|---|---|---|---|---|---|
| default (centroid anchor) | 15/36 | 26/36 | 0.36 % | 8.4 % | 0.065 % |
| binary SDF (no sub-pixel correction) | 15/36 | 27/36 | 0.32 % | 8.4 % | 0.064 % |
| anchor = image origin | 7/36 | 23/36 | 3.5 % | 22.6 % | 0.15 % |
| no edge / crack steering | 15/36 | 26/36 | 0.49 % | 9.1 % | 0.064 % |

Findings:

- Integer-pixel shifts are exact with the centroid anchor. With the origin anchor even a 1 px shift changed
  one crack (Hausdorff 18 %).
- Sub-pixel shifts are **not chaotic but not smooth either**: most of the graph moves by well under 0.1 %,
  the far ends of long cracks by 0.2 to 0.5 %, and in 10 of 36 cases a root changed, in 21 of 36 the structure
  changed (a different seed, a different termination, or a branch gained or lost).
- The sub-pixel SDF correction and the steering rules make no measurable difference. The instability comes
  from the discrete choices (which seed wins a near-tie, hit or miss at a junction), not from the SDF.

Expected crawl in Live mode if the graph is rebuilt every frame: constant shimmer of a few pixels at 1920 on
long cracks, plus a visible pop every few frames.

### E4: retype and degenerate inputs

No crash and no hang in the final version; every case finishes in under 0.52 s. One crash was found and fixed
on the way (see the last row).

| Case | Seeds | Cracks | Vertices | Total length | Note |
|---|---|---|---|---|---|
| Serif "Tram" | 9 | 10 | 248 | 0.94 | fine; serif tips are picked as corners |
| Thin strokes (Inter Thin) | 8 | 11 | 240 | 0.91 | works; stroke ends score as corners, stroke sides still score partially |
| "EXIT 12" | 8 | 8 | 143 | 0.54 | fine |
| Inter Black "Tram" | 8 | 7 | 156 | 0.59 | fine |
| Plate, no text | 4 | 4 | 77 | 0.29 | border seeds only, mostly short free tips |
| Tiny plate (6 % x 4 % of frame) | 1 | 1 | 5 | 0.016 | one crack; its width is relative to the frame, so it is huge relative to the plate |
| Plate touching the frame | 6 | 6 | 121 | 0.46 | one crack ends on the frame; no seeds on the frame |
| Positive text (letters are paint) | 4 | 4 | 51 | 0.19 | short cracks across strokes; plausible |
| Empty image | 0 | 0 | 0 | 0 | early out |
| All paint | 0 | 0 | 0 | 0 | no boundary, so no cracks at all |
| All paint, `frame_is_edge` | 6 | 5 | 364 | 1.43 | long cracks from the frame; exceeds Coverage 1.2 (cap is checked only before a crack starts) |
| Portrait 1080 x 1920 | 6 | 7 | 125 | 0.46 | fine |

Failure found: "all paint + `frame_is_edge`" raised a division by zero. The disk average was edge-replicated,
so the score was 1 everywhere and its gradient 0. Fixed by treating outside-the-frame as non-paint in that
mode and guarding the zero gradient.

### E5: timing and counts

Python, median of 5 runs, milliseconds. Proportions only.

| Stage | 1920 x 1080 source | 3840 x 2160 source |
|---|---|---|
| Resample to analysis | 16 | 40 |
| SDF (two EDTs + blur) | 111 | 107 |
| Corner score (two FFT disk convolutions, labelling) | 113 | 107 |
| Seeds (Python loop over about 4000 boundary pixels) | 50 | 51 |
| Growth | 6 | 6 |
| Raster | 8 | 12 |

Analysis (SDF + corner score) is about 70 % of the time and is independent of the source size. Growth and
raster are negligible.

Counts over 32 seeds, "Tram" plate (perimeter 3.91 long-edge units):

| Setting | Seeds | Cracks | Branches | Vertices min / mean / max | Total length min / mean / max |
|---|---|---|---|---|---|
| Default | 8 | 6 to 9 | 0 to 2 | 136 / 192 / 277 | 0.51 / 0.73 / 1.06 |
| Dense (density 6, coverage 6, branch rate 4, spacing 3 %) | 23 | 19 to 28 | 0 to 7 | 369 / 461 / 569 | 1.39 / 1.74 / 2.15 |

Vertex bound: vertices <= (Coverage + `max_len`) / `step` + 2 per crack. At defaults that is about 470; the
largest observed was 277. A cap of **2048 vertices** covers Coverage up to about 7 at the default step; 4096
is generous. Each vertex is 4 numbers (x, y, birth time, width factor).

### E6: bit determinism

Same input and seed, run twice in one process and again in two separate processes with different
`PYTHONHASHSEED`: identical SHA-256 of the serialised graph
(`9a3679963c5cca64...` for seed 1). Different seeds give different hashes. This is same-machine determinism
only; the pipeline uses float FFT, `log`, `atan2`, `cos`, `sin`, which are not guaranteed bit-equal on another
platform or in Swift.

## Known problems (look)

- **No guaranteed dominant crack.** Rank 0 always runs until it hits something, but its length depends on where
  it starts: longest crack is 0.11 to 0.30. The target's "T to top border" crack appears in some seeds only.
- **Hooks at the ends.** Steering to perpendicular incidence shows as a small hook in the last 3 %, and the
  anti-hugging rule produces an S-shaped crack near the plate corner in seed 1 (a border crack that runs along
  the neighbouring border and is then forced into it).
- **Edge hugging in narrow gaps.** Between letters closer than about 2 x `edge_zone` (the r/a gap) a crack can
  still follow the letter outline for a while before it lands (seeds 6 and 7).
- **Too smooth at close range.** At 1920 the strokes look like clean vector curves with a regular fine wobble.
  Real cracks have sharper kinks and ragged, chipped edges; this needs edge noise or a displacement in the
  raster stage, not more heading noise.
- **Corner cracks leave along the bisector +-40 degrees,** so many run diagonally. The photo suggests they
  prefer to continue perpendicular to one of the two edges.
- **Free tips dominate** (0 to 7 of 6 to 9 cracks); T-junctions are rare (0 to 3). Acceptable for "sparse",
  but fewer cracks "end on another edge" than in the target description.
- **Width is uniform across cracks of one depth** apart from 25 % modulation; no relation between a crack's
  length or age and its width.
- **Thin strokes:** stroke sides still get a partial corner score when the stroke is thinner than the small
  radius (0.5 %), so seeds there are not limited to stroke ends.

## Recommendations for the spec

1. **Do not promise identical cracks from re-analysis at another resolution.** State instead: the crack graph
   is a cached asset in normalised coordinates, computed once from a canonical analysis image and reused for
   every render scale. Rasterising the same graph at proxy or half resolution is exact by construction.
2. **If the graph must be rebuilt per render scale,** the only reproducible set-up found is: analysis size is
   an integer divisor of every render size, and the proxy is an exact box-downsample of the full image. The
   host does not guarantee the second condition, so expect the "re-rendered" rows of E2: same roots at half
   resolution of UHD, single cracks jumping at quarter resolution.
3. **Never upscale into the analysis.** If the source is smaller than the analysis size, the result differs
   substantially (E2, 480 px source). Either lower the analysis size for that render or reuse the cached graph.
4. **Keep 1024 as the analysis size.** 480 and 512 are more fragile under re-rasterisation and the corner
   radii become 2 to 7 px.
5. **Live mode: do not re-seed per frame.** Build the graph at a reference frame, and move it with the paint
   (centroid translation at minimum; an affine fit if the layer scales or rotates). Rebuild only when the mask
   changes shape. Otherwise expect shimmer of 0.2 to 0.5 % on long cracks and a pop every few frames (E3).
6. **Specify the stability devices explicitly,** because each one fixed a measured failure: smooth priority
   field anchored at the paint centroid; saturating corner term; sub-pixel corner apex by mean shift;
   per-crack stream keyed by lattice cell (offset half a cell); one draw per step; sequential growth in rank
   order.
7. **Drop the sub-pixel SDF correction** from the spec unless something else needs it; a plain exact EDT of the
   binary mask (Felzenszwalb, integer squared distances) measured the same.
8. **Define cross-platform determinism as "same graph within tolerance", not bit-equal,** or require integer /
   fixed-point arithmetic for the mask, EDT and scores and table-based trigonometry. Float FFT and libm calls
   will not match between Python and Swift bit for bit.
9. **Vertex cap 2048** (default graphs use under 300), with the bound formula from E5 so Coverage and step
   limits can be derived.
10. **Decide the two policy cases:** an all-paint frame gives no cracks unless the frame counts as an edge
    (`frame_is_edge`); and width, lengths and spacing are relative to the frame, so a small plate in a large
    frame gets one oversized crack. A scale relative to the paint's bounding box or to the SDF maximum would
    fix the second.
11. **Make Coverage a hard cap during growth** (truncate the running crack) if the spec wants the number to be
    exact; in the prototype it is only checked before a crack starts.
12. **Corner radius:** 1.5 % with a second 0.5 % radius worked for heavy and serif faces at this text size.
    It should scale with the text, not the frame, for the same reason as item 10.

## Files

- `crack_proto.py`: the prototype (single file).
- `out/results.json`: all numbers.
- `out/e1_contact_tram_seeds1-8.png`: look, 8 seeds.
- `out/e1_hero_tram_seed1.png`: full 1920 x 1080 frame.
- `out/e1_growth_seed1.png`: Growth 0.25 / 0.5 / 0.75 / 1.0.
- `out/e1_debug_mask.png`, `e1_debug_sdf.png`, `e1_debug_corner.png`, `e1_debug_seeds.png`,
  `e1_debug_birth.png`: analysis stages.
- `out/e2_resolution_overlay.png`: graphs from 3840 (blue) against 1920 and 480 (red).
- `out/e2_analysis_1024_vs_480.png`: same seed analysed at 1024 and at 480.
- `out/e3_shift_overlay.png`: reference (blue) against shifted (red), both anchors.
- `out/e4_variants.png`: the 12 retype and degenerate cases.
- `out/e4_thin_debug_corner.png`: corner score on thin strokes.
