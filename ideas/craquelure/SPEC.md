# Craquelure: spec v0.1

**Status:** first spec, nothing built · **Date:** 2026-12-06 · **Owner:** Gregor (Xpycode)

Craquelure is an FxPlug 4 filter for Motion and Final Cut Pro that grows sparse, tapered paint cracks on a stencil layer, procedurally and live, from whatever text the user types.

This spec supersedes the [owner handoff](HANDOFF.md). It differs from the handoff where the [source check](../../research/2026-12-06-craquelure-verification.md) corrected a platform fact, where the [Python prototype](../../research/experiments/craquelure/RESULTS.md) measured a problem, or where the owner decided an open question. Section 2 lists every such change.

Nothing in this spec has been run in Motion or Final Cut Pro. Platform statements come from Apple's documentation and from the source of shipping plug-ins. Items that still need the Mac are tagged **V1–V16** and listed in section 12.

## 1. Goal and reference look

The input is a paint layer with a stencil cut out of it, for example a red rectangle with the letters "Tram" knocked out. The output is the same layer with cracks in the paint film through which the wall shows.

The reference is a photo of a sprayed stencil plate on a wall, damaged by sun and thermal cycling:

- Cracks are sparse. Most of the paint is intact.
- Cracks start at stencil corners (ends of the T crossbar, the r terminal, the feet of the m) and at the plate's outer edge.
- They leave the edge roughly at right angles, bend gradually, branch rarely and taper to points.
- They usually end on another edge (the next letter or the plate border) or on an earlier crack.
- There is at least one long dominant crack (from the top of the T to the top border) and several short ones.

In coating terms this is cracking (ASTM D661): breaks through the film to the substrate. It is not crazing, alligatoring or mud-cracking, which are closed-cell networks.

## 2. Decisions

### 2.1 Owner decisions (interview, 2026-12-06)

| Question | Decision |
|---|---|
| Distribution | Personal use first, built release-ready: sandbox, Hardened Runtime and team signing from M0, so notarising later is packaging only. |
| Name and bundle ID | Craquelure, `com.lucesumbrarum.craquelure` (XPC service: `com.lucesumbrarum.craquelure.xpc`). |
| v1 use | An FCP title where the text is typed in FCP, and an effect for opaque footage and photos. Color Key is therefore v1. |
| Locked geometry | Not committed to v1. A spike directly after M0 (S1) tests whether single-frame analysis works. The owner decides after the spike. |
| Preview versus export | Decided together with the Locked spike. Until then the v1 guarantee is the one in section 6.4. |
| Footage flicker | Reference Frame geometry is v1, gated on spike S2. If the host refuses, v1 footage use is limited to stills. |

### 2.2 Changes from the handoff

| Handoff | This spec | Reason |
|---|---|---|
| FxPlug 4.3.4, FCP 12.4, Motion 6.4 | Build against the newest SDK on the Mac. FxPlug 4.3.6 with FCP 13.0 and Motion 7.0 is reported as current; the SDK needs macOS 14.6 or later. | Source check. Confirm installed versions (V1). |
| Analysis space derived from the input bounds | Analysis frame derived from the paint's own bounding box (section 6.2). | A filter's input is the object's bounds, not the canvas, and may move per frame. A frame that follows the paint also keeps cracks stable when the plate translates or scales. |
| "Identical at every quality, proxy and resolution" | Rasterising one graph at any scale is identical. Re-analysing at another resolution is not (section 6.4). | Prototype E2: no configuration a host can guarantee reproduced the graph. |
| Live re-analysis every frame, with crawl as a documented downside | Three geometry sources: Current Frame, Reference Frame, Locked (section 6.3). | Prototype E3: sub-pixel changes re-route a crack in over half the cases. Video grain would do this every frame. |
| SDF by jump flooding or 8SSEDT | Exact integer distance transform on the CPU. | Both handoff options are approximate. An exact transform is cheap at 1024 px and bit-exact. |
| Seed selection by PRNG draws along the boundary | A smooth priority field, with six explicit stability devices (section 7.5). | Each device fixed a measured failure in the prototype. |
| Coverage 0–1, default 0.3 | Coverage is a hard cap on total crack length in long-edge units, default 1.2. | Prototype: at the reference look the total is 0.5–1.1. |
| `NeedsFullBuffer` might differ by mode | Always YES. | `properties` is read once per instance and cached. |
| Metal API Validation must be off | It may stay on. | Fixed in FxPlug 4.3.1. |
| Gyroflow Toolbox as Swift reference | FxBrightness, FxKit and Spectra are the Swift references. | Gyroflow Toolbox is Objective-C and Rust. |
| Mix slider "VERIFY; if not, add one" | No own Mix parameter. | Motion adds Mix to every filter plug-in. Templates publish it (V10). |
| Locked uses a push button plus the analysis API | Unchanged in outline, but gated on spike S1. | No documentation or sample shows a single-frame analysis. |
| Row order not mentioned | Normalise by `imageOrigin`. | Motion is bottom-left, FCP is top-left. |
| One capsule per segment | One rounded cone per segment, combined by maximum coverage. | Width varies along a segment, and adding coverage would double-cover joins and T-junctions. |
| No edge texture | Edge Roughness parameter. | Prototype: cracks read as clean vector curves at close range. |

## 3. Scope

**v1**

- One FxPlug 4 filter, Metal only, Apple silicon, written in Swift.
- Directed path growth from corners, edges, random points and up to six manual roots.
- Region from source alpha or from a colour key.
- Growth and Opening animation.
- Four output modes and a Debug View.
- Geometry from the current frame or from a reference frame (subject to S2).
- A pure Swift engine package and a command-line tool that renders PNGs.
- Two Motion templates: an FCP title and an FCP effect.

**Decided after spike S1:** Locked geometry (v1 or v2).

**v2:** pruned Voronoi pattern, Luma region, tracking for moving-camera footage.

**Non-goals:** overspray and soft edges (done in Motion with Blur and Clouds), paint flakes and chips, 3D, shard displacement, tiled rendering, Intel Macs, OpenGL.

## 4. Workflows

**Title in Final Cut Pro (primary).** The user adds the Craquelure title, types text and picks a paint colour. Cracks form around the letters. Retyping re-forms them. Published controls: Text, Paint Color, Growth, Opening, Seed, Density, Width, Output, Mix.

**Effect on footage or photos.** The user drops the Craquelure effect on an opaque clip, sets Region Source to Color Key, picks the paint colour and tolerance, and sets Geometry to Reference Frame for moving video. Locked-off shots and stills are supported. Moving-camera shots are not.

**Motion.** The filter is applied to a group, with all parameters available.

## 5. Platform and architecture

### 5.1 Targets

| Item | Value |
|---|---|
| Hosts | The owner's installed Final Cut Pro and Motion (V1). Reported current: FCP 13.0, Motion 7.0. |
| SDK | Newest FxPlug SDK on Apple's Downloads page. Reported current: 4.3.6. |
| Build | Xcode from the FxPlug 4 template, Swift, Wrapper Application scheme. |
| Hardware | Apple silicon only. |
| Signing | Team certificate from M0. Hardened Runtime on. Sandbox on for both targets unless V13 fails. |

### 5.2 Components

```
Craquelure/
  Packages/CrackEngine/        pure Swift, no FxPlug or Metal import: region, frame, distance
                               transform, corner score, seeding, growth, graph, serialisation
    Tests/CrackEngineTests/    determinism, invariants, degenerate inputs, stability metrics
  Packages/CrackRender/        Metal: resample, coverage pass, composite pass, debug views
  Tools/crackcli/              in.png + params.json -> out.png + debug PNGs
  Craquelure.xcodeproj
    Craquelure                 wrapper app (registers the plug-in; later: help and install check)
    CraquelureXPC              FxTileableEffect, parameters, plug-in state, cache
  Shaders/Crack.metal          shared by the plug-in and the CLI
  TestImages/                  clean stencils only
  Reference/                   the owner's photo: a target, never an input
  Motion/                      title and effect templates, built by hand in Motion
```

`CrackRender` is separate from the engine so the CLI and the plug-in share one renderer and the engine stays testable without a GPU.

### 5.3 Render contract

`properties` (static, read once):

| Key | Value | Why |
|---|---|---|
| `NeedsFullBuffer` | YES | Geometry depends on the whole image. |
| `ChangesOutputSize` | NO | Output rect equals input rect. |
| `VariesWhenParamsAreStatic` | NO | Output depends only on input and parameters. |
| `MayRemapTime` | YES | Reference Frame reads the input at another time. |
| `DesiredProcessingColorInfo` | linear RGB | Compositing is done in linear light. |
| `PixelTransformSupport` | scale and translate, set explicitly | The documentation disagrees on the default. |

`pluginState(at:quality:)` reads every parameter and returns a new `NSData` holding a versioned, fixed-layout value: all parameters, the reference time, and the render time. Nothing else reaches the renderer. No parameter API is called from `renderDestinationImage`, `sourceTileRect` or `destinationImageRect`.

`scheduleInputs` requests the effect source at the reference time when Geometry is Reference Frame, in addition to the current frame (V15).

`renderDestinationImage`:

1. Decode the plug-in state. Pick the geometry image: the current source, the reference-time source, or none (Locked).
2. Obtain the crack graph (section 6.5).
3. Draw (section 8) into the destination tile. With `NeedsFullBuffer` the tile is the whole image.

If the source list is empty, or the reference tile carries a `requestError`, the plug-in falls back to the current frame and, in Debug View, shows a marker.

Limits accepted from the platform: inputs above about 16,384 px on a side fail with a host error, and `NeedsFullBuffer` carries a host-side performance cost.

### 5.4 Threads and process

Host calls arrive on background threads and overlap. Several instances probably share one XPC process (V8), and the host may kill that process at any time.

- All shared state is one cache object guarded by a lock. Cached graphs are immutable.
- No per-instance mutable state is kept between calls. Everything derives from the plug-in state and the input image.
- One `MTLCommandQueue` per device. The device cache takes a lock.
- Pipeline states are created per pixel format: RGBA16Float, RGBA32Float and BGRA8Unorm.

## 6. Coordinates, geometry sources and guarantees

### 6.1 Spaces

| Space | Definition |
|---|---|
| Pixel space | Texels of an `FxImageTile`. Row order is given by `imageOrigin`. |
| Document space | `inversePixelTransform` applied to pixel space: square pixels at full resolution, y up. |
| Analysis frame | An axis-aligned rectangle in document space that encloses the paint. |
| Analysis image | The analysis frame resampled so its long edge is 1024 px. All geometry is computed here. |
| Graph space | Analysis-frame coordinates normalised so the long edge is 1.0. All lengths in section 7 are in these units. |

The plug-in never assumes that `imagePixelBounds` starts at zero or matches the canvas. Proxy media, reduced quality and non-square pixels appear only as scale in the pixel transform and need no special handling beyond using it.

### 6.2 Analysis frame

The frame is the bounding box of the region mask, located to sub-pixel precision at the 0.5 crossing, mapped to document space and expanded by 4% of its long edge on every side.

- The bounding box is found on the GPU at input resolution. The outermost rows and columns are refined from their mean coverage.
- In Color Key mode, connected components smaller than 0.01% of the image are removed first, so stray keyed pixels cannot move the frame.
- Where the paint touches the input image border, the frame is clipped there. The border is not a paint edge: no cracks start on it, and a crack that reaches it ends there.
- If the mask is empty the filter passes the image through.

Because the frame follows the paint, the same plate gives the same analysis image wherever it sits and at whatever size. All crack dimensions scale with the paint, not with the canvas.

This is a design hypothesis from the prototype's shift experiment, not yet a measured result. Test T-S2 in section 10 measures it. If it does worse than anchoring on the input bounds, the fallback is input bounds plus a Fixed Resolution group in the templates.

### 6.3 Geometry sources

Parameter 1, Geometry:

| Mode | Graph comes from | Use |
|---|---|---|
| Current Frame (default) | The input at the render time | Static stencils. Retyping re-forms cracks at once. |
| Reference Frame | The input at one chosen time, for every frame | Text that animates inside the filtered group; video with grain. Still follows retyping. |
| Locked (after S1) | A graph stored in the project | Exact repeatability across resolutions and machines. |

In Reference Frame and Locked modes the graph keeps its document-space position while the current frame's paint may move away from it. Cracks only remove or replace paint that is present in the current frame.

The reference time is parameter 27, in frames from the start of the effect, converted to a time in `pluginState` through the timing API (V15).

### 6.4 What is guaranteed

| Guarantee | Statement |
|---|---|
| G1 Repeatable | The same analysis image, parameters and engine version give a bit-identical graph, on any run and after reopening the project. |
| G2 Scale-exact | One graph drawn at any render scale is the same drawing. Thin cracks fade by coverage; they never vanish or change shape. |
| G3 Order-free | A frame's output depends only on its inputs and parameters. Forward, reverse, scrubbed and shuffled renders agree. |
| G4 Animation-safe | Growth, Opening, Width, colours and Output never change the graph. |

Not guaranteed without Locked:

- **Preview equals export.** At reduced quality the host re-rasterises the stencil, the analysis image differs slightly, and single cracks can take another route. Prototype, UHD against HD: all crack origins matched in 8 of 8 seeds, the full structure in 5 of 8. At a quarter of UHD whole cracks changed. Full-quality preview equals export. An export is always consistent within itself.
- **Machine independence.** The analysis image is resampled on the GPU. Another GPU model may differ in the last bit and flip a near-tie.

In Current Frame mode a change of under one pixel in the stencil can re-route a crack. Translating or scaling the whole plate should not, because the analysis frame follows the paint. Deforming it will.

### 6.5 Cache

- **Key:** a 128-bit hash of the 8-bit analysis image, the analysis frame's aspect, all geometry parameters and the engine version.
- **Not in the key:** Growth, Opening, Width, Taper, Edge Roughness, Output, colours, Debug View.
- **Value:** the immutable graph and the analysis by-products that Debug View needs.
- **Policy:** least recently used, 32 entries, one lock. A miss computes outside the lock. Two threads computing the same key both succeed and store equal values.

The cache is an optimisation only. After a restart of the XPC service the first frame recomputes and gives the same graph (G1).

Per frame, before the cache can answer, the plug-in computes the region mask, the frame and the analysis image, reads it back (at most 1 MB) and hashes it.

## 7. Engine

Lengths are in graph-space units (fractions of the analysis frame's long edge) unless marked px, which means analysis pixels. Default values are the prototype's final values. They are starting values for M2 and M3, not fixed constants.

### 7.1 Region

| Region Source | Paint coverage per pixel |
|---|---|
| Source Alpha | The pixel's alpha. |
| Color Key | 1 where alpha ≥ 0.5 and the un-premultiplied colour lies within Key Tolerance of Key Color in Oklab, else 0, with a soft edge of 10% of the tolerance. |

Key colour and pixels are both in the working space. They go through the same working-space to Oklab conversion, using the project gamut from the colour gamut API.

### 7.2 Analysis image

The region coverage is area-averaged into the analysis image and quantised to 8 bits. When the source is smaller than the analysis image, it is sampled bilinearly. The binary mask is coverage ≥ 128.

### 7.3 Distance field

An exact Euclidean distance transform of the binary mask (Meijster or Felzenszwalb–Huttenlocher) on integer squared distances, positive inside the paint, with the nearest boundary point kept per pixel. Directions are taken from a copy blurred with a 1.5 px Gaussian.

### 7.4 Corner score

For each boundary pixel, the mean coverage inside a disk, computed as integer sums over precomputed row spans, at two radii: 1.5% and 0.5%. The score is the smaller of the two.

- About 0.5 on a straight edge, 0.75 where a letter's corner pokes into the paint, 0.25 at an outward paint corner.
- Scores below 0.53 count as straight edge. The corner term saturates at 0.68.
- Edge weights fade to zero between 0.45 and 0.38, so outward paint corners get no seeds.
- The second radius stops strokes thinner than the first from scoring as one long corner.

### 7.5 Seeding

Seed weight per boundary pixel: `1.0 × corner^CornerBias + 0.03 + 0.12 × BorderCracks' × onOuterBorder`, where `corner` is the saturated corner term in 0–1 and the outer border is the boundary of the mask's outside component.

Origin modes: Corners (the weights above), Edges (uniform on all boundaries), Random (points inside the paint, weighted toward edges by distance).

Count: `round(Density × perimeter)`, perimeter in graph units. Minimum spacing between seeds 6%. A seed within 2.5% of an existing crack is skipped.

The six stability devices. Each is required, because each fixed a measured failure:

1. **Smooth priority field.** A seed's priority is a smooth value-noise field (cell 5%) evaluated at its position, divided by its weight. Seeds are taken greedily in priority order. Drawing by index into the boundary list re-seeds everything when one pixel flips.
2. **Field anchored to the paint.** The field's origin is the paint centroid, not the image origin.
3. **Saturating corner term.** The same corner otherwise scored 0.73–0.92 depending on sub-pixel position, and ranks swapped.
4. **Sub-pixel corner apex.** A corner seed is refined by mean shift. Its start direction is the gradient of the disk-averaged coverage there: the edge normal on straight edges, the bisector at corners.
5. **Per-crack random stream keyed by lattice cell,** offset half a cell from the priority lattice, not by rank.
6. **One random draw per step, unconditionally.**

Manual roots are added before procedural seeds and count toward spacing.

### 7.6 Growth

Cracks grow one at a time in priority order, each followed depth-first by its branches. A crack is a polyline with a fixed step of 0.4%.

**Heading.** Base heading plus a bounded noise offset that is a smooth function of arc length: a broad term (Curvature, up to 0.55 rad at the default, lattice 10%) and a fine term (Roughness, 0.18 rad, lattice 1.4%). Turning is never accumulated, which would give spirals. The start heading is jittered by Spread on straight edges and by up to ±40° about the bisector at corners.

**Steering.** Changes the base heading by at most 7° per step:

- Inside the root zone (first 2.5% of arc length) the crack keeps moving away from its root edge.
- Within 3% of an edge it turns to meet the edge at a right angle. This is disabled until the crack has left the edge zone of its own root edge once.
- A crack that stays in an edge zone for more than 4.5% of arc length is turned into the edge with rising strength.
- Within 2.5% of an earlier crack it turns to meet that crack at a right angle.

**Length.** Short cracks draw a length log-uniformly from 3–14%. With probability 0.3 a main crack instead runs until it hits something, capped at Max Length. The first-ranked crack always does.

**Branching.** Rate 1.5 per unit length at the default, none in the first 3% and at least 5% apart. Angle 25–60° to either side. Width × 0.6, length × 0.7, at most two levels deep.

**Ends.**

| End | Condition | Width at the end |
|---|---|---|
| Edge | Leaves the paint. Snapped to the boundary and extended 1.5 px beyond it so no paint sliver remains. | Full |
| Junction | Within 0.5% of an earlier crack. Snapped onto that crack's segment. | Full |
| Frame | Reaches the input image border. | Full |
| Free tip | Length used up, or Coverage reached. | Tapers to zero |

Cracks shorter than 1.5% are discarded. Coverage is a hard cap: the running crack is cut to a free tip when the total reaches it. The graph is capped at 2,048 vertices. Default graphs in the prototype used 136–277.

### 7.7 Birth times

Each vertex has a birth time in 0–1 used by Growth.

- A main crack starts at a staggered offset and advances with arc length. All times are normalised so the last vertex of the graph is born at 1.
- A branch starts at its parent's time at the junction, or later.
- A crack that ends in a junction is delayed so it never arrives before the target crack exists at that point.
- Manual roots start at 0.

### 7.8 Graph format

One format serves the cache, the CLI and the Locked parameter.

| Field | Type |
|---|---|
| Magic, format version, engine version | 4 bytes, UInt16, UInt16 |
| Analysis frame in document space | 4 × Float64 |
| Crack count, vertex count | UInt16, UInt16 |
| Per crack: first vertex, vertex count, parent crack or none, parent vertex, depth, start end type, finish end type, width factor | fixed 12 bytes |
| Per vertex: x, y (Int16, graph space × 16384), birth (UInt16), width factor (UInt8), reserved (UInt8) | 8 bytes |

A full graph is under 20 KB.

### 7.9 Determinism rules

1. Geometry is computed on the CPU only. The GPU resamples and draws.
2. Masks, distances and corner sums are integers.
3. Randomness is SplitMix64, keyed by Seed and lattice cell. No time, no global stream.
4. No `Foundation` or `libm` transcendentals in the engine. Sine, cosine, arctangent and logarithm come from the engine's own implementations built on add, multiply, divide and square root, so an OS update cannot change a saved project's cracks.
5. Every ordering has a total tie-break (priority, then y, then x).
6. Any change that alters graphs increments the engine version. Until the first release the version may change freely and cracks in old projects may change with it. From the first release, section 13 applies.

## 8. Renderer

**Pass 1, coverage.** The CPU clips the graph to the current Growth and writes one instance per visible segment: two end points and two end radii, in graph space. The vertex shader maps them through the analysis frame to document space and through the pixel transform to the tile. The fragment shader evaluates the distance to a rounded cone and writes coverage with maximum blending into a single-channel target.

- Half-width in graph units: `Width × 0.0005 × Opening × profile × crackFactor`. Width 3.0 is 0.3% of the paint's long edge.
- Profile: 1 at a root and at edge, junction and frame ends. Toward a free tip it falls as `(1 − s/L)^p`, with `p` from Taper.
- Along-length width modulation of 25%, from the stored width factor.
- **Growth:** a vertex is visible when its birth time ≤ Growth. The last visible segment is cut at the exact position. The moving tip tapers over the last 0.08 of time.
- **Minimum width:** when the half-width falls below 0.375 output px it is held there and coverage is scaled down by the ratio. Thin tips fade instead of disappearing at reduced quality.
- **Edge Roughness:** the distance is perturbed by value noise sampled in graph space, by at most 40% of the local half-width, so edges are ragged and identical at every scale.

**Pass 2, composite.** `c` is crack coverage, `in` is the premultiplied source (V5).

| Output | Result |
|---|---|
| Transparent Cutout (default) | `out.rgba = in.rgba × (1 − c)` |
| Substrate Color | `out.rgb = mix(in.rgb, substrate.rgb × in.a, c)`, `out.a = in.a` |
| Crack Matte (Gray) | `out = (c, c, c, 1)` |
| Crack Matte (Alpha) | `out = (c, c, c, c)` |

- Values are never clamped. Extended-range and HDR values pass through.
- Colour parameters arrive converted to the working space and are used as they are.
- Row order follows each tile's `imageOrigin`.
- With no cracks, the matte modes output black or transparent, not the source.

**Debug View** replaces the output with one of: Region, Distance, Corner Score, Seeds with start directions, Graph coloured by end type, Birth Time, Analysis Frame. It is the main way a remote developer sees what the plug-in does on the owner's Mac.

## 9. Parameters

IDs are permanent. ID 26 is unused. Parameters marked *hidden* are created from the first build so that projects saved by v1 already contain them. IDs 300–302 are not used. No parameter is shown, hidden or disabled at run time, because of an FCP 13.0 inspector bug with duplicate instances.

| ID | Name | Type | Range | Default | Geometry |
|---|---|---|---|---|---|
| 1 | Geometry | popup: Current Frame, Reference Frame | | Current Frame | yes |
| 2 | Lock Cracks | push button, *hidden* until Locked ships | | | |
| 3 | Pattern | popup: Directed, *hidden* until v2 | | Directed | yes |
| 4 | Origin | popup: Corners, Edges, Random | | Corners | yes |
| 5 | Seed | integer | 0–9999 | 1 | yes |
| 6 | Growth | percent | 0–100% | 100% | |
| 7 | Opening | percent | 0–100% | 100% | |
| 8 | Density | float | 0–8 | 2.0 | yes |
| 9 | Coverage | float | 0–4 | 1.2 | yes |
| 10 | Corner Bias | float | 0–8 | 2.0 | yes |
| 11 | Border Cracks | float | 0–1 | 0.3 | yes |
| 12 | Spread | angle | 0–45° | 15° | yes |
| 13 | Curvature | float | 0–1 | 0.5 | yes |
| 14 | Roughness | float | 0–1 | 0.3 | yes |
| 15 | Branching | float | 0–1 | 0.2 | yes |
| 16 | Max Length | float | 0–1 | 0.6 | yes |
| 17 | Width | float | 0–20 | 3.0 | |
| 18 | Taper | float | 0–1 | 0.8 | |
| 19 | Output | popup: Cutout, Substrate, Matte Gray, Matte Alpha | | Cutout | |
| 20 | Substrate Color | colour | | warm off-white | |
| 21 | Region Source | popup: Alpha, Color Key | | Alpha | yes |
| 22 | Key Color | colour | | red | yes |
| 23 | Key Tolerance | float | 0–0.5 | 0.15 | yes |
| 24 | Debug View | popup, section 8 | | Off | |
| 25 | Edge Roughness | float | 0–1 | 0.3 | |
| 27 | Reference Frame | integer, not animatable | 0–100000 | 0 | yes |
| 100–159 | Manual Root 1–6 | group of five, below | | disabled | yes |
| 200 | Locked Graph | hidden, not animatable | | empty | |
| 201 | Engine Version | hidden integer, not animatable | | current | yes |

Manual root *n* (1–6) uses base ID `90 + 10n`: base = group (collapsed), +1 Enable (toggle), +2 Position (point), +3 Direction (angle), +4 Length (0–1, default 0.3), +5 Width Scale (0–2, default 1).

Mappings from slider to engine value: Curvature × 1.1 rad, Roughness × 0.6 rad, Branching × 7.5 per unit length. Border Cracks' in section 7.5 is Border Cracks ÷ 0.3.

Conventions confirmed by the source check: percent sliders store 1.0 for 100%. Angles are created in degrees, counter-clockwise, and read in radians. Points are 0–1 from the bottom-left of the object the filter is applied to.

Geometry parameters should not be keyframed: every new value grows a different graph. The templates do not publish them as animatable.

**Preset "Tram"** (stored in the title template): Corners, Density 2.0, Coverage 1.0, Branching 0.15, Taper 0.85, Roughness 0.3, and manual root 1 above the T pointing up to the border. The prototype shows the dominant top crack appears only for some seeds, so the manual root is what guarantees it.

## 10. Testing

### 10.1 Engine (automated, `swift test`)

| ID | Test |
|---|---|
| T-D1 | Golden hash: fixed fixtures and seeds give a fixed graph hash, in Debug and in Release (V14). |
| T-D2 | The same input run twice, and on two threads at once, gives equal bytes. |
| T-I1 | Every vertex lies in the paint or within 2 px of its boundary. |
| T-I2 | No two cracks cross. They touch only at recorded junctions. |
| T-I3 | Causality: no branch is born before its parent's junction vertex, and no crack arrives at a junction before the target exists there. |
| T-I4 | Total length ≤ Coverage, vertices ≤ 2,048, and growth ends within a bounded step count. |
| T-I5 | Changing any non-geometry parameter leaves the cache key unchanged. Changing any geometry parameter changes it. |
| T-X1 | Degenerate inputs neither crash nor hang: empty, all paint, plate without text, tiny plate, plate touching the border, thin strokes, serif, positive text, portrait, a 1 × 1 image. |
| T-S1 | Resolution stability, reported not asserted: fixtures re-rasterised at full, half and quarter size. Metrics: seeds with all roots matched, seeds with the same structure, Hausdorff distance. |
| T-S2 | Shift and scale stability, reported not asserted: the plate moved by sub-pixel offsets and scaled by 0.5–2. |
| T-P1 | Geometry under 50 ms at 1024 px on Apple silicon, Release build. |

T-S1 and T-S2 start from the prototype's numbers as the baseline. The engine port must not be worse. Target for T-S2 with the paint-anchored frame: the same structure in at least 90% of cases.

### 10.2 Renderer (automated, offscreen Metal)

| ID | Test |
|---|---|
| T-R1 | The four output modes on a premultiplied, semi-transparent source match reference values per pixel. |
| T-R2 | Cutout over black, white and checkerboard shows no fringe. |
| T-R3 | Values above 1 and below 0 pass through unchanged where there is no crack. |
| T-R4 | The same graph at full, half and quarter scale: downsampled full-scale coverage matches reduced-scale coverage within tolerance, and every free tip is still present at quarter scale. |
| T-R5 | Top-left and bottom-left origin tiles give the same picture. |
| T-R6 | Growth 0, 0.25, 0.5, 0.75, 1: coverage only ever increases. |
| T-R7 | All three pixel formats render. |
| T-P2 | Draw under 3 ms at UHD. Whole-frame overhead on a cache hit under 5 ms. |

### 10.3 Look (CLI, by eye)

The CLI renders contact sheets of seeds 1–8 on clean stencils next to the reference photo. Test images are clean reconstructions of the plate. New cracks over the already-cracked photo cannot be judged.

Known look problems inherited from the prototype, to fix in M3 and M5: hooks at perpendicular arrivals, edge-hugging in narrow gaps between letters, corner cracks leaving diagonally where the photo suggests perpendicular to one edge, free tips outnumbering edge-to-edge cracks, and uniform width across cracks of one depth.

### 10.4 Host (manual, on the Mac)

The V checks in section 12 and the acceptance list in section 14.

## 11. Milestones

Each milestone ends with its exit criteria met and a note of results in the project repository.

| ID | Milestone | Exit criteria |
|---|---|---|
| M0 | Pass-through | Template builds and is signed with the team certificate. Appears in Motion and FCP. Passes the image through unchanged. Save and reopen works. V1–V4, V6, V13 and V16 recorded. Bundle ID, plug-in UUID and all parameter IDs fixed. |
| S1 | Spike: Locked | Throwaway branch. V11 and V12 answered in Motion, in an FCP title and on an FCP clip. Owner decides Locked for v1 or v2. |
| S2 | Spike: Reference Frame | Throwaway branch. V15 answered: the reference-time source arrives in all three contexts at matching resolution, and playback speed is acceptable. |
| M1 | One crack | CLI and renderer. One manual root with taper, antialiasing, all output modes. T-R1 to T-R7 pass. |
| M2 | Analysis and seeding | Region, frame, distance field, corner score, seeds, with debug PNGs. T-X1 passes. T-S2 measured; frame policy confirmed or switched to the fallback. |
| M3 | Growth | Directed paths, branching, ends, birth times. T-D, T-I and T-P1 pass. T-S1 reported. Contact sheets reviewed by the owner. |
| M4 | Plug-in integration | Parameters, plug-in state, cache, Debug View, pixel transforms. V7 and V8 recorded. Current Frame works in Motion and FCP. |
| M5 | Animation and look | Growth and Opening, Edge Roughness, look fixes. Acceptance items 3–6 pass. |
| M6 | Geometry sources | Reference Frame if S2 passed. Locked if S1 passed and the owner chose v1. |
| M7 | Color Key and templates | Color Key with cleanup. Effect template and title template with the Tram preset. V9 and V10 recorded. |
| M8 | Release readiness | Archive, notarise and staple once as a dry run. Install on a clean user account. No public release. |

The Python prototype is a reference for the port, not a normative implementation. Where it and this spec disagree, the spec wins. Where the spec is silent, the prototype's behaviour is the starting point.

## 12. Checks that need the Mac

| ID | Question | When |
|---|---|---|
| V1 | Installed FCP, Motion, macOS, Xcode; newest FxPlug SDK; does the template build | M0 |
| V2 | The input rect, and where the document-space origin lies, for a filter on a Motion group, a Fixed Resolution group, a group inside an FCP title, and an FCP clip. Does either move when text animates | M0 |
| V3 | `imageOrigin` in each host; an asymmetric test image stays upright | M0 |
| V4 | Pixel formats in the viewer, on export, in 8-bit and HDR projects | M0 |
| V5 | Premultiplied alpha in and out | M1 |
| V6 | With `NeedsFullBuffer`, is the input the same when the canvas is zoomed, panned or partly hidden | M0 |
| V7 | Document-space bounds at Half, Quarter and with proxy media | M4 |
| V8 | Do instances share one process; does the cache persist; behaviour after a forced kill | M4 |
| V9 | Does retyping title text in FCP re-render at once, with no stale frames | M7 |
| V10 | Is Mix visible in FCP only when published | M7 |
| V11 | Thread of the push-button selector | S1 |
| V12 | Can `desiredAnalysisTimeRange` return one frame; which image arrives for a filter on a group inside a title; does a value set in `cleanupAnalysis` survive save and reopen; custom parameter or hidden string | S1 |
| V13 | Is a sandboxed XPC service accepted by both hosts | M0 |
| V14 | Same graph hash in Debug and Release | M3 |
| V15 | `scheduleInputs`: must the current frame be requested too; does the reference-time source arrive for a group, a title and a clip; timing API calls that convert a frame offset to a time; cost per frame | S2 |
| V16 | How hosts treat parameters added in a later version when opening an older document; is a hidden parameter's default stored | M0 |

## 13. Risks

| Risk | Effect | Response |
|---|---|---|
| Reduced-quality preview differs from the export | The owner picks a seed in preview and the export shows a different crack | Documented. Judge at full quality. Locked removes it. T-S1 tracks it. |
| Locked depends on an analysis API with a long bug history | Locked slips or is dropped | Spike S1 before any design depends on it. Reference Frame covers crawl and grain without it. |
| `scheduleInputs` does not deliver the reference frame in a title | Reference Frame unavailable there | Spike S2. Fallback: stills only for footage; animate the group, not the text. |
| Input rect or document origin moves per frame | Reference Frame and Locked graphs drift | V2 at M0. Templates use a Fixed Resolution group. |
| Engine changes alter cracks in saved projects | Old projects look different after an update | Engine Version parameter. From the first release, old versions stay selectable or the change waits for a major version. Decide the policy at M8 (V16). |
| The look does not reach the reference | Cracks read as generated | Contact-sheet review at M3 and M5 against the photo. Manual roots for art direction. |
| Color Key on real footage is noisy | Ragged region, unstable frame | Despeckle, Reference Frame, Region debug view. Not a keyer: for hard cases, key upstream and use Source Alpha. |
| FCP 13.0 inspector bug with dynamic flags | Wrong controls shown | No run-time show, hide or disable. |

## 14. Acceptance (by eye, on the owner's Mac)

1. "Tram" in a heavy sans: most cracks start at letter corners and the plate edge, several connect a letter to the border, large areas stay intact. It reads like the photo.
2. Retyping the text re-forms cracks around the new letters. The same Seed gives the same result after reopening the project.
3. Growth from 0 to 100%: cracks grow from their origins, and branches appear only once the parent reaches the junction. No popping and no flicker.
4. Opening widens the cracks and holds at 100%.
5. Forward, reverse and scrubbed playback match at full quality.
6. Fine tips stay visible at quarter-resolution preview.
7. Cutout edges are clean over black, white and footage. Matte modes with no cracks give black or transparent.
8. Moving the whole plate by its group transform leaves the cracks fixed to the paint.
9. Reference Frame: text animating inside the group, and a locked-off clip with grain, show steady cracks.
10. Several instances on different clips do not interfere.
11. Full-quality preview matches the export. Reduced-quality preview may differ in single cracks unless Locked is used.
12. If Locked ships: preview at any quality matches the export, and animating the text leaves the cracks in place.

## 15. Open questions

- Installed host and OS versions (V1).
- The reference photo is not in this repository. It is needed in `Reference/` when the project repository is created.
- Locked in v1 or v2: decided after S1.
- Engine version policy after the first release: decided at M8.

## 16. Build notes

Confirmed by the source check unless marked.

- Sparse SDK: `ADDITIONAL_SDKS = /Library/Developer/SDKs/FxPlug.sdk`, `FRAMEWORK_SEARCH_PATHS = /Library/Frameworks $(inherited)`.
- Name the XPC product with an `XPC` suffix, or the build fails with "Multiple commands produce…".
- Ad-hoc signing can fail for Swift plug-ins. Use the team certificate.
- `PluginManager.framework`: replace "Code Sign On Copy" with a Run Script phase that copies and force-signs it. Turn off "Based on dependency analysis" and User Script Sandboxing for that phase.
- Swift 6: `@NSApplicationMain` becomes `@main`. The sample `MTLDeviceCache` needs an `NSLock` and `@unchecked Sendable`.
- Take method signatures from the Xcode template, not from Apple's reference pages, which print `Int` where compiling code uses `UInt`.
- Copy the Info.plist structure from the template. Use static registration. Generate a new plug-in UUID and group UUID.
- The plug-in class needs `@objc(Name)` matching `className`. Push-button targets are `@objc` and take no argument.
- Never call `startAction` or `endAction` from code the host called (push-button selectors, `parameterChanged`). It can hang.
- `addParameters` does not run when a document loads. `finishInitialSetup` never runs in FCP. Values cannot be set in `pluginInstanceAddedToDocument`.
- Registration: launch the wrapper app once, then `pluginkit -m -p FxPlug | grep -i craq`.
- A crashed plug-in is restarted. Three crashes in 30 seconds disable it. Logs are in `~/Library/Logs/DiagnosticReports`.
- Under the debugger the output texture may report read-only usage and trip Metal validation.
- Notarisation: Developer ID on both targets, Hardened Runtime, `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = YES` on the XPC target.

Reference code: [FxBrightness](https://github.com/FidelityFuze/FxBrightness) (Swift, full buffer, non-square pixels), [FxKit](https://github.com/jslinker/FxKit) (Swift), Spectra (Swift, custom parameters), [Gyroflow Toolbox](https://github.com/latenitefilms/gyroflowtoolbox/) (Objective-C: analysis API, hidden string parameter), [FCP Cafe FxPlug notes](https://fcp.cafe/developers/fxplug).

Literature is listed in the [source check](../../research/2026-12-06-craquelure-verification.md#reference-list-corrected). The closest prior art is Wyvill, van Overveld and Carpendale, *Rendering Cracks in Batik* (NPAR 2004), which grows cracks along a distance-transform gradient.
