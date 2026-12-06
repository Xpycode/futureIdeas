# HANDOFF — "Craquelure": procedural paint-crack FxPlug for Motion / Final Cut Pro

> Owner handoff, saved 2026-12-06. Text below is as received. The [spec](SPEC.md) supersedes it; corrections from the source check are in the [verification note](../../research/2026-12-06-craquelure-verification.md).

Owner: Gregor (Xpycode). Target: Claude Code on Gregor's Mac.
Status: research done (rev 2, merges three independent research passes), nothing built yet.
This file is the spec plus the known pitfalls. Items marked **VERIFY** must be checked against the installed SDK before relying on them.

---

## 0. Decisions log (what was considered and why)

| Idea | Verdict | Reason |
|---|---|---|
| Buy Pixel Film Studios **Shatter** | Rejected as solution, kept as precedent | FxPlug 4 + Metal + Voronoi, but it makes 3D glass fragments that tumble with gravity/refraction. Nothing documented about open thin cracks, taper, crack matte, or edge-anchored origins. |
| CoreMelt **SliceX** hand-drawn masks | Rejected | Art-directed but static; breaks the "type any text in FCP" requirement. |
| Motion-only rig (Cellular/Crystallize + Edges) | Rejected for final, OK as quick sketch | Voronoi edges are closed cells (crazing). The reference has open, tapered, sparse cracks. |
| Reading the reference as "shards with displacement/rotation" | Rejected | It's a flat sprayed paint film on a wall. There's no offset or rotation; cracks are where the film split and the wall shows through. |
| Reading "cracks may run invisibly through the pale letters" | Rejected as physics, harmless as art | The letters are *absence* of paint (stencil), so there's no film there to crack. Cracks end at letter edges. |
| **Directed path growth** as primary generator | **Adopted** | Coherent direction, controllable taper/branching/termination. Supported in literature (crack patterns as graphs with width profiles — Martinet et al.; stress-driven — Iben & O'Brien). |
| **Pruned Voronoi** as optional second generator | **Adopted for v2** | Gives more angular, "networked" cracks. Must prune to open paths and let tips stop mid-edge. |
| **Separate Growth and Opening** | **Adopted** | Growth = how far cracks have propagated. Opening = how wide the reached part has become. Better animation, and a crack can hold indefinitely. |
| **Live vs Locked geometry** (analysis API) | **Adopted** | Live = fully dynamic (default, what Gregor asked for). Locked = analyze once, store the result in a parameter → no crawling when text animates, and enables tiling. |
| **Region selection** for opaque inputs | **Adopted** | Source alpha can't find the red layer in flattened footage/photos. Add a color key. |
| Manual roots | **Adopted (optional group)** | For art direction on top of procedural seeding. |

## 1. Goal

An **FxPlug 4 filter** that takes a stencil layer (e.g. a red rectangle with letters knocked out) and grows **realistic paint-film cracks** on it. Fully procedural, no pre-drawn assets, reacts live to whatever text/font the user types in FCP.

Reference look (sprayed "Tram" stencil on a wall, sun/thermal-cycling damage):
- Sparse cracks; most of the red stays intact.
- Cracks **start at stencil corners** (T crossbar ends, r terminal, m stem bottoms) and at the outer rectangle edge.
- They run roughly **perpendicular away from the edge**, bend gradually, branch rarely, **taper to points**.
- They usually **end on another edge** (next letter or the rectangle border) or on an earlier crack.
- At least one long dominant crack (above the T to the top border), several short ones.

Non-goals for v1: overspray/soft edges (done in Motion with Blur + Clouds), paint flakes/chips, 3D, shard displacement.

## 2. Platform facts (checked Dec 2026)

- Hosts: Final Cut Pro 12.4 / Motion 6.4 (macOS 26.6+).
- **FxPlug SDK 4.3.4** (Jan 28 2026) is the latest; needs macOS 13+. Download: Apple Developer → Downloads → "FxPlug". FxPlug 3 is no longer supported.
- FxPlug 4 is **out-of-process**: a **wrapper app** + an **XPC service** that holds the plug-in code. Sandboxed.
- Rendering: `FxTileableEffect`. Images arrive as `FxImageTile` (IOSurface-backed); get a `MTLTexture` via `metalTexture(for:)` on the device for `deviceRegistryID`. Tiles carry a `CGColorSpace` (since 4.1).
- OpenGL deprecated since 4.3.3 → **Metal only**.
- Methods: `properties`, `addParameters`, `pluginState(at:quality:)`, `destinationImageRect`, `sourceTileRect`, `renderDestinationImage`; optional `parameterChanged`, `scheduleInputs`.
- `pluginState` is built **without image access** and parameter APIs are **not** available inside render. Everything render needs must be in `pluginState` (serializable values only; no pointers, no live GPU objects).
- **FxAnalysisAPI / FxAnalyzer** (FxPlug 4.1+): the plug-in can ask the host to run a forward or backward analysis pass over the clip, on CPU or GPU. Used for Locked mode (§4).

## 3. Core architecture problem: global analysis vs tiling

Crack geometry depends on the **whole** alpha (corners, edges, termination). FxPlug wants to tile.

- **Live mode (v1 default):** set `kFxPropertyKey_NeedsFullBuffer = YES`. The host then doesn't tile and supplies full buffers (since 4.2.2 even when the canvas isn't fully visible). Without it, if you can't handle tiles, the host keeps asking for smaller tiles down to 2×2, renders nothing, and logs an error. Limit: inputs above ~16,384 px per side cause a user-facing error (fine for titles). `destinationImageRect` = source `imagePixelBounds`; `sourceTileRect` = full source bounds.
- **Locked mode (v2):** geometry comes from a stored parameter → it's in `pluginState` → render needs only the local tile → tileable. **VERIFY** whether `NeedsFullBuffer` can differ by mode (it's a static property; if not, keep it YES in both modes; tiling is only a perf bonus).

## 4. Live vs Locked geometry

**Live (default):** every render, the plug-in analyzes the incoming alpha, builds the crack graph (cached, §5), and draws it. Retype text → cracks re-form instantly. Downside: if the text moves or scales *inside* the filtered group, the alpha changes each frame and the cracks crawl. Documented workaround: animate the group's transform, not the text inside it.

**Locked:** the user clicks "Lock Cracks" (push-button param) → the plug-in requests analysis via `FxAnalysisAPI` at the current frame (**VERIFY**: whether a single-frame analysis is possible, or the plug-in has to analyze the range and keep only the reference frame). It stores the resulting **crack graph** (roots + polylines + birth times, in normalized coordinates) in a **custom parameter** (`NSSecureCoding` class). Render then uses only that stored graph: stable under any animation, and survives project reopen and XPC restarts. "Unlock" returns to Live.

Store the graph compactly (Float16 or quantized Int16 coordinates). Cap the size (e.g. ≤ 4,000 vertices) because it gets serialized into the project.

## 5. Determinism and concurrency (where it will look broken if done wrong)

1. **Identical at every quality/proxy/resolution.** Do analysis in a **normalized, fixed-resolution analysis space** (e.g. long edge = 1024 px), derived from the input bounds in *document* space via `inversePixelTransform`, never in raw incoming pixels. Rasterize back with `pixelTransform`. Handle non-square pixels. Thin tips must survive ¼-resolution preview: enforce a minimum rendered width of ~0.75 output px and fade the tip by coverage rather than letting it disappear.
2. **No flicker.** Use a seeded PRNG (SplitMix64/PCG) derived only from `Seed` (+ crack index). No time-based seeding. No GPU-order-dependent geometry.
3. **Order independence.** Forward, reverse, scrubbed, and shuffled-frame renders must agree. A frame's output depends only on (input alpha, params at that time).
4. **Growth/Opening never change geometry.** The graph is grown to completion once; animation only reveals and widens it.
5. **Cache:** LRU keyed by hash(analysis-alpha) + hash(geometry params). Width, color, Growth and Opening must hit the cache. The XPC process persists, but it can be restarted at any time, so the cache is only an optimization.
6. **Concurrency:** FxPlug 4 can process overlapping render requests. The cache is guarded by a lock; cached graphs are **immutable** value types; `MTLDeviceCache` gets an `NSLock` (see §8). Changing a slider must never mutate data another render is using.

## 6. Algorithm

Keep the engine in a **pure Swift package (`CrackEngine`) with no FxPlug dependency**, testable from the CLI on PNGs (§9).

### 6.1 Region (what counts as "paint")
Region Source popup:
- **Source Alpha** (default): paint = alpha > 0.5. Right for Motion titles/stencils.
- **Color Key**: paint = pixels within `Key Tolerance` of `Key Color` (compare in a perceptual-ish space, e.g. Oklab, after converting from the working space). For opaque footage or flattened graphics like the reference photo.
- (v2) **Luma**.
Mask Preview is available through Debug View.

### 6.2 Analysis (analysis resolution)
- Binarize → `paint` mask.
- **SDF** of the paint boundary: Jump Flooding (Rong & Tan 2006; log2(N) Metal compute passes) or CPU 8SSEDT. Either is fine at 1024 px.
- SDF gradient = edge normal pointing into the paint.

### 6.3 Seeding (Origin popup)
- **Corners** (default): stress concentrates at **re-entrant corners of the paint film**, i.e. where a letter's convex corner pokes into the paint. **Corner score** per boundary pixel = fraction of paint in a disk of radius r (≈1–2% of the long edge): straight edge ≈ 0.5, re-entrant 90° ≈ 0.75, convex paint corner ≈ 0.25. Seed probability ∝ `max(0, score − 0.5)^CornerBias` + a small uniform edge term + an **outer-border** term (`Border Cracks`).
- **Edges**: uniform along all boundaries.
- **Random**: anywhere in the paint, weighted toward edges by SDF.
- **Manual roots** (additive with any mode): up to 6 collapsed groups, each with Enable, Position (point param), Direction (angle), Length, Width Scale.
- Poisson-disk spacing so seeds don't cluster. Seed count from `Density` × perimeter, then **cap the total crack length** (`Coverage` budget) so most of the paint stays intact. Reference preset: about 4–10 main paths.

### 6.4 Growth — directed paths (primary)
Each crack is a polyline grown in fixed steps (≈0.4% of the long edge):
- **Initial direction:** SDF gradient (perpendicular into the paint); at corners use the corner bisector; ± `Spread` jitter.
- **Per step:** direction changes smoothly, never independent random per step (that zigzags). Use two noise octaves along arc length: `Curvature` (broad bends) + `Roughness` (fine irregularity). Optionally pull gently toward the local edge-perpendicular.
- **Branching:** probability `Branching` per step; children at ±25–60°, narrower start width, smaller length budget; max depth 2–3. Record the **junction** explicitly.
- **Termination:**
  - reaches a hole/outside (SDF < 0) → snap onto the edge, stop;
  - within ε of an existing crack → stop with a **T-junction** (steer toward ~90° in the last few steps; later cracks meet earlier ones near right angles);
  - length budget used up → **free tip** (tapered).
- Per vertex: position (normalized), **birth time** `t` (arc length from root ÷ longest path). A child's `t` starts at its parent's `t` at the junction, so **a branch can't appear before its parent reaches the junction**. Independent manual roots start at 0.
- Spatial hash grid for proximity queries.

### 6.5 Growth — pruned Voronoi (v2, optional `Pattern` = Voronoi)
1. Deterministic jittered sites (density from `Cell Size`).
2. Build the Voronoi diagram — candidate: **jc_voronoi** (C, MIT). Pin a reviewed commit and keep the license notice. **VERIFY** the license at the pinned commit.
3. Edges + vertices → graph; clip to the paint region.
4. Pick roots (same seeding as §6.3), walk connected edges, preferring continuity of direction, within length/branch budgets.
5. Remove cycles and excess branches; **let paths stop partway along an edge** (tips must not all land on Voronoi vertices).
6. Resample to a polyline, add slight Roughness, then feed the same graph format → same renderer.
Caveat if anyone tries a shader-only Voronoi: **F2 − F1 is not the geometric distance to a cell border** (Worley's F1/F2 are distances to the nearest and second-nearest sites). The true border distance is the projection onto the bisector: `dot(0.5·(p1+p2) − x, normalize(p2 − p1))`. Irrelevant for the graph approach, but avoid the trap.

### 6.6 Rasterization (Metal, every render)
- Segment buffer → instanced quads; the fragment shader evaluates distance to the segment (capsule) for antialiased coverage.
- **Width profile:** `Width × Opening × profile(s)`, where `profile` is full at the root and narrows toward free tips (`Taper`); T-junction ends stay at full width; children are narrower. Width is in analysis-space units, converted to output px via the pixel transform.
- **Growth reveal:** a vertex is visible if `t ≤ Growth`; the last visible segment is clipped partially for smooth growth; a moving tip is always tapered.
- **Opening:** scales width over time (keyframe Opening separately, e.g. grow at hairline width, then open).
- **Output modes** (popup):
  - *Transparent Cutout* (default): remove source coverage. Input is premultiplied (**VERIFY** in the SDK headers/docs): `out.rgba = in.rgba × (1 − c)`. Multiply **rgb and alpha**, otherwise edges get contaminated.
  - *Substrate Color*: `out.rgb = mix(in.rgb, Substrate × in.a, c)`, alpha unchanged → no fill outside the source's existing coverage.
  - *Crack Matte (Gray)*: white cracks on black, alpha 1.
  - *Crack Matte (Alpha)*: rgb = white × c, alpha = c.
- Never clamp the whole image to 0–1: preserve extended-range/HDR values (float textures). Color params arrive already converted to the working space, so **don't convert them again**.
- Mix: FCP may already provide a Mix slider for effects (**VERIFY**); if not, add one.

## 7. Parameters (stable IDs, publishable from Motion)

| ID | Name | Type | Default |
|---|---|---|---|
| 1 | Geometry | popup Live / Locked | Live |
| 2 | Lock Cracks | push button | — |
| 3 | Pattern | popup Directed / Voronoi (v2) | Directed |
| 4 | Origin | popup Corners / Edges / Random | Corners |
| 5 | Seed | int | 1 |
| 6 | Growth | percent | 100% |
| 7 | Opening | percent | 100% |
| 8 | Density | float 0–2 | 1.0 |
| 9 | Coverage | float 0–1 | 0.3 (total-length budget) |
| 10 | Corner Bias | float 0–8 | 3.0 |
| 11 | Border Cracks | float 0–1 | 0.3 |
| 12 | Spread | angle 0–45° | 15° |
| 13 | Curvature | float 0–1 | 0.3 |
| 14 | Roughness | float 0–1 | 0.2 |
| 15 | Branching | float 0–1 | 0.2 |
| 16 | Max Length | float 0–1 | 0.35 |
| 17 | Width | float | 1.5 |
| 18 | Taper | float 0–1 | 0.8 |
| 19 | Output | popup Cutout / Substrate / Matte Gray / Matte Alpha | Cutout |
| 20 | Substrate Color | color | warm off-white |
| 21 | Region Source | popup Alpha / Color Key | Alpha |
| 22 | Key Color / 23 Key Tolerance | color / float | red / 0.15 |
| 24 | Debug View | popup Off / Region / SDF / Corner score / Seeds / Graph / Birth time | Off |
| 100–159 | Manual Root 1–6 (group: Enable, Position, Direction, Length, Width Scale) | — | disabled |
| 200 | Locked Graph | custom param, hidden | empty |

`FxParameterCreationAPI_v5`. Never renumber IDs. Debug View is essential: Gregor can see Motion; Claude Code can't.

**Preset "Tram"**: Corners, Coverage 0.25, Branching 0.15, Taper 0.85, Roughness 0.2, one manual root above the T pointing up to the border.

## 8. Project setup & known gotchas

- Start from the **FxPlug 4 Xcode template** (it already has a basic Metal renderer + registration); build with the "Wrapper Application" scheme.
- Sparse SDK since 4.1: `ADDITIONAL_SDKS = /Library/Developer/SDKs/FxPlug.sdk`, `FRAMEWORK_SEARCH_PATHS = /Library/Frameworks $(inherited)`.
- Swift: if the wrapper and XPC share a product name → "Multiple commands produce…" → suffix the XPC with `XPC`.
- Ad-hoc signing can fail for Swift plug-ins → sign with the team cert.
- Hardened Runtime: "Code Sign On Copy" of `PluginManager.framework` can fail → Run Script phase that copies and force-signs.
- Swift 6 + sample code: `@NSApplicationMain` → `@main`; `NSLock` around `MTLDeviceCache.deviceCaches`, mark `@unchecked Sendable`.
- One `MTLCommandQueue` per GPU is enough (thread-safe).
- Turn **off Metal API Validation** when debugging, otherwise SIGABRT in render.
- The host restarts a crashed plug-in; 3 crashes in 30 s → "Plugin has stopped responding". Logs: `~/Library/Logs/DiagnosticReports`.
- Registration: launch the wrapper app once, then `pluginkit -m -p FxPlug | grep -i craq` (`-mv` for detail).
- Fresh UUID if anything is copied from samples.
- Delivering to FCP: wrap the filter in a **Motion "Final Cut Effect" template** (and the title template in §10, M7) to publish controls.
- Later distribution: notarize (Hardened Runtime + entitlements on wrapper and XPC; archive → notarize → staple).

Reference code:
- Apple sample `FxDynamicRegistration` (`PAEMTLBrightnessRenderer`, `SimpleScale` for pixel transforms).
- FxKit (MIT, Swift): https://github.com/jslinker/FxKit
- FxBrightness with tiling + non-square pixels: https://github.com/FidelityFuze/FxBrightness
- Gyroflow Toolbox: https://github.com/latenitefilms/gyroflowtoolbox/
- FCP Cafe FxPlug notes: https://fcp.cafe/developers/fxplug
- jc_voronoi (v2): https://github.com/JCash/voronoi
- Papers: Iben & O'Brien, "Generating Surface Crack Patterns" (Graphical Models 2009); Desbenoit, Galin, Akkouche 2005 (crack atlas/profiles); Martinet et al. (crack graphs with width profiles); Rong & Tan 2006 (Jump Flooding).

## 9. Repo layout

```
Craquelure/
  Packages/CrackEngine/          # pure Swift: region, SDF, seeding, growth, graph, (v2) voronoi
    Sources/CrackEngine/
    Tests/CrackEngineTests/      # determinism + order-independence tests
  Tools/crackcli/                # in.png + params.json → out.png + debug PNGs (offscreen Metal)
  Craquelure.xcodeproj
    Craquelure (wrapper app: install/help)
    CraquelureXPC (FxTileableEffect, params, cache, Metal renderer)
  Shaders/Crack.metal            # capsule raster, composite modes, debug views (shared with CLI)
  TestImages/                    # CLEAN stencils (not the cracked photo): "Tram" bold sans, serif, thin, 4K, opaque-red-on-white
  Reference/IMG_0786.jpeg        # Gregor's photo — target only, never an input
  Motion/                        # .moef effect + .moti title templates (built by hand in Motion)
```

The CLI is the main iteration loop: Claude Code renders PNGs, looks at them, and tunes against the reference photo side by side. Test on a **clean reconstruction** of the red plate; putting new cracks over the already-cracked photo makes the result impossible to judge.

## 10. Milestones

1. **M0 – Pass-through.** Template builds, registers, appears in Motion + FCP, passes the image through. NeedsFullBuffer set. Project save/reopen OK.
2. **M1 – One convincing crack (CLI).** A single manual root: taper, AA, all 4 output modes, cutout edges clean over black/white/checker.
3. **M2 – Analysis + seeding (CLI).** Region, SDF, corner score, seeds; debug PNGs.
4. **M3 – Graph growth (CLI).** Directed paths, branching, termination, birth times; determinism tests.
5. **M4 – FxPlug integration.** Params, Debug View, cache with locking, pixel-transform scaling; Full vs Half quality identical.
6. **M5 – Growth + Opening animation.** Parent/child timing; arbitrary-order rendering agrees.
7. **M6 – Locked mode** (FxAnalysisAPI + custom param graph).
8. **M7 – Motion templates.** Effect (.moef) and title (.moti): red rectangle + Text as Stencil Alpha in a group → Craquelure on the group → Blur + Clouds overspray → publish Text, Color, Growth, Opening, Seed, Density, Width, Output.
9. **M8 (v2) – Pruned Voronoi backend**, Luma region, tiling in Locked mode.

Perf targets: geometry < 50 ms at 1024 analysis res (Apple silicon); raster < 3 ms at UHD.

## 11. Acceptance (by eye, Gregor)

- "Tram" in a heavy sans: most cracks start at letter corners and the rectangle edge, many connect letter ↔ border, large areas stay intact; reads like the photo.
- Retype the text: cracks re-form around the new letters; the same Seed gives the same result after reopening the project.
- Growth 0→100%: cracks grow from their origins, branches appear only once the parent reaches the junction; no popping, no flicker. Then Opening widens them; holds indefinitely at 100%.
- Forward, reverse, and scrubbed playback all match; Half-quality playback = Full render.
- Fine tips stay visible at ¼-res preview.
- Cutout edges are clean over black, white and footage. Matte modes give black/transparent with no cracks, not the original image.
- Locked mode: animate the text inside the group → cracks stay put.
- Multiple instances on different clips don't interfere.

## 12. Open questions for Gregor

- Plug-in name/bundle ID (placeholder `com.xpycode.craquelure`).
- Personal use or notarized release on apps.lucesumbrarum.com?
- Is Live-only enough for v1 (skip M6), given that you animate titles mostly by transform?
