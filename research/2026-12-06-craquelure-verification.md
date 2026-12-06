# Craquelure: source check of the handoff (2026-12-06)

The [handoff](../ideas/craquelure/HANDOFF.md) marks several items **VERIFY** "against the installed SDK". The cloud session has no Mac and no SDK, so this check is documentary. Nothing here was run in Motion or Final Cut Pro. The [spec](../ideas/craquelure/SPEC.md) uses the corrected facts and carries the open items as on-Mac checks (V1–V16 below; the spec's section 12 is the working list).

## How it was checked

Three research agents read, in parallel:

- Apple's FxPlug documentation through its JSON endpoints (`developer.apple.com/tutorials/data/documentation/professional-video-applications/…`).
- FCP Cafe's FxPlug page and news through its source repository (`github.com/CommandPost/FCPCafe`), including the mirrored FxPlug release notes and quoted replies from the FxPlug team.
- Source of real FxPlug 4 plug-ins: FidelityFuze/FxBrightness (Swift), jslinker/FxKit (Swift), elliotttate/Spectra (Swift), latenitefilms/gyroflowtoolbox (Objective-C + Rust).
- Apple Developer Forums threads (132430, 132854, 699601, 708894, 747944, 783902, 827169).
- For the algorithm: the jc_voronoi, SplitMix64 and PCG repositories directly; papers through publisher and index pages.

Limits: `support.apple.com`, `fcp.cafe` itself, `iquilezles.org`, `arxiv.org` and most publisher sites were blocked by the session's network policy. Items resting only on search snippets are marked *snippet*. Apple's sample projects ship only inside the SDK installer and were not readable.

## Corrections to the handoff, most important first

1. **Versions are one generation behind.** FCP Cafe reports FxPlug **4.3.6** shipping with **Final Cut Pro 13.0 / Motion 7.0** on 18–19 Nov 2026; SDK 4.3.6 "requires macOS 14.6 or later" and bumps the XPC connection version to 12. FxPlug 4.3.5 shipped with FCP 12.3 / Motion 6.3 (July 2026). FCP 12.4 / Motion 6.4 (29 Sep 2026) did not update the SDK. FxPlug 4.3.4 (28 Jan 2026, macOS 13+) exists as the handoff says but is not the latest. Minimum macOS of FCP 13 is 26.6 per one third-party report (*snippet*).
2. **The input image is not the canvas.** No FxPlug page says what rectangle a filter on a Motion group or an FCP title receives. The evidence points to the bounds of the object the filter is applied to, which can change per frame: Apple's reply "There is no way to get the project dimensions. You can get a filter's input dimensions" (forum 132430), and the Motion guide's "By default, Fixed Resolution is disabled and the size of the group is determined by the layers in that group" (*snippet*). The handoff's "analysis space derived from the input bounds" is therefore only stable if the bounds are stable. The spec fixes this with a Fixed Resolution group in the templates and by snapping the analysis frame (spec §5.2).
3. **Row order differs by host.** `FxImageTile.imageOrigin`: "Images in Motion have a bottom-left origin. Images in Final Cut have a top-left origin." A whole-image analysis must normalise row order or cracks mirror vertically between Motion and FCP.
4. **Single-frame analysis for Locked mode is unproven.** No documentation or sample narrows `desiredAnalysisTimeRange`; every sample returns the full input range. One Apple reply (forum 708894) recommends "asking it for a few frames at a time". What the analyzer receives for a filter on a group inside a title is undocumented, and the area has a long bug history (10.6.9 title regression, 1-pixel borders fixed in 4.2.8, "incorrect inputs during analysis" fixed in 4.3.4, an FCP 12.3 regression reported by FxFactory). Locked mode needs a spike on the Mac before the design depends on it.
5. **Do not wrap push-button or `parameterChanged` code in `startAction`/`endAction`.** Apple: "Use the startAction and endAction commands only when the host application didn't call your code… calling startAction when the host calls your plug-in can cause hangs." Parameter get/set works directly in a push-button selector since 4.2.2, and selectors take no argument since 4.2.1.
6. **`properties` is static.** "Called once per plug-in instantiation and the result is cached." `NeedsFullBuffer` cannot differ by mode; this answers the handoff's §3 VERIFY. Tiling in Locked mode would need a second plug-in class or is simply not done.
7. **Metal API Validation no longer has to be off.** That was a 4.3 workaround; 4.3.1: "Metal API validation can be used when debugging plugins." One remaining trap: under the debugger the output texture can report `usage` as shader-read only (forum 747944).
8. **Premultiplied alpha is not stated in the FxPlug 4 documentation.** Only old pro-apps-dev posts say "FxPlug output must be premultiplied" (*snippet*). Treat as premultiplied in and out, and test (V5).
9. **The default working space is linear**, in the project gamut (Rec.709 or Rec.2020), with legal values below 0 and above 1. Colour parameters are created from sRGB defaults and read back already converted to the working space (`kFxParameterFlag_DONT_REMAP_COLORS` opts out). This confirms the handoff's "don't convert them again" and matters for Color Key, which compares pixels with a key colour.
10. **Three pixel formats arrive**: RGBA16Float (normal), RGBA32Float and BGRA8Unorm. Pipeline states are per format.
11. **Swift signatures.** Apple's reference pages print `sourceImageIndex: Int` and `quality: FxQuality`; compiling plug-ins use `UInt` for both. Take signatures from the Xcode template. `pluginState` must return a new `NSData` on each call.
12. **Lifecycle.** `addParameters` is not called when a document loads; `finishInitialSetup` never runs in FCP; setting values in `pluginInstanceAddedToDocument` fails (FCPCafe issue 378). FCP shows only parameters published from the Motion template.
13. **Dynamic show/hide is risky in FCP 13.0.** Issue 580 (Nov 2026): inspector show/hide state gets mixed up between duplicate effect instances when a plug-in changes hidden or disabled flags. Parameter ID 300 shows a stray slider when published (issue 309); 4.3.6 reserves 300–302 for generators.
14. **Custom parameter size is undocumented.** A hidden custom parameter works (4.2.0), but every host-initiated action sends all parameter values to the XPC service, so large blobs cost on each call. Gyroflow Toolbox stores its payload as base64 in a hidden string parameter instead.
15. **Gyroflow Toolbox is Objective-C, not Swift.** It is a reference for analysis and hidden parameters only. FxBrightness, FxKit and Spectra are the Swift references.
16. **Citations.** "Martinet et al." is Martinet, Galin, Desbenoit, Akkouche, *Procedural Modeling of Cracks and Fractures*, SMI 2004; the graph-with-profile-curves description fits Desbenoit, Galin, Akkouche, *Modeling cracks and fractures*, The Visual Computer 2005. Iben & O'Brien exists as SCA 2006 and Graphical Models 2009. Full list below.

## Confirmed as written

| Handoff claim | Evidence |
|---|---|
| FxPlug 4 is out of process (wrapper app + XPC service) | Apple docs; all four reference projects |
| `FxTileableEffect` method set; `parameterChanged`, `scheduleInputs` optional | Apple reference page |
| No parameter access at render time | "If you call `FxParameterRetrievalAPI_v6` at render time, it will return nil" |
| Without `NeedsFullBuffer` the host shrinks tiles to 2×2, then renders nothing and logs | FxPlug team reply quoted on FCP Cafe |
| Full buffers even when the canvas is partly hidden, since 4.2.2 | 4.2.2 release note |
| About 16,384 px per side limit with a user-facing error | FxPlug team: "16,384 pixels on any side in MOST cases" |
| Tiles carry a `CGColorSpace` since 4.1 | 4.1 release note |
| OpenGL deprecated | 4.3.2 / 4.3.3 release notes |
| Render calls overlap | Apple, thread safety article: called "often on multiple threads at the same time" |
| `FxParameterCreationAPI_v5`; IDs in 1…9998 | Apple reference |
| Motion adds a Mix slider to filter plug-ins | "A Mix slider parameter is automatically added [to] filter plug-ins" |
| FCP needs a Motion template wrapper | Apple docs |
| Sparse SDK build settings; "Multiple commands produce…" fix; ad-hoc signing issue; PluginManager re-sign script; Swift 6 fixes | 4.0.0, 4.1.0, 4.3.4 release notes |
| Three crashes in 30 s disables the plug-in; `pluginkit -m -p FxPlug` | FCP Cafe; Apple |
| Re-entrant corners concentrate stress | Williams 1952: for a 270° paint wedge the stress scales as r^−0.456 |
| Later cracks meet earlier ones near 90° | Bohn, Pauchard, Couder 2005; Goehring 2013 |
| Corner score is a known measure | Area integral invariant: Manay et al. 2006; Pottmann et al. 2009 |
| F2 − F1 is not the border distance | Quilez, "Voronoi edges" (*snippet*) |
| jc_voronoi is MIT | Repository; latest tag v0.10.2 (25 Jul 2026). v0.10.0 broke the API and fixed robustness bugs, so pin v0.10.x or later and build with doubles |

Details worth keeping:

- **`FxImageTile`** (read-only): `ioSurface`, `imagePixelBounds`, `tilePixelBounds`, `pixelTransform`, `inversePixelTransform`, `deviceRegistryID`, `colorSpace`, `field`, `fieldOrder`, `imageOrigin`, `eyeType`, `imageSource`, `parameterID`, `mediaTime`, `requestError`. `metalTexture(for:)` on the device matching `deviceRegistryID`.
- **Pixel transform.** `inversePixelTransform` maps pixels to document space: square pixels, full resolution, origin at the image centre, y up. Proxy, Half/Quarter, "Better Performance" and non-square pixels appear only as scale in the transform. Do not assume `imagePixelBounds` starts at 0.
- **Property keys**: `NeedsFullBuffer` ("incurs a significant performance penalty and makes your plug-in unable to render large input images"), `ChangesOutputSize`, `VariesWhenParamsAreStatic`, `DesiredProcessingColorInfo` (default linear), `MayRemapTime` (default true), `PixelTransformSupport` (docs conflict on the default; set it explicitly), `DrawsInScreenSpace`.
- **Parameter API.** Point parameters are 0–1 from the bottom-left of the object the filter is applied to. Percent sliders store 1.0 for 100%. Angle sliders are created in degrees, counter-clockwise, and read in radians. Retrieval is valid in `pluginState`, `parameterChanged`, push-button selectors and analysis callbacks.
- **Analysis API.** `desiredAnalysisTimeRange`, `setupAnalysis`, `analyzeFrame`, `cleanupAnalysis`; started with `startForwardAnalysis` / `startBackwardAnalysis`; one analysis per instance. Apple's sample stores results with `setCustomParameterValue` from `analyzeFrame` and `cleanupAnalysis`. Since 4.3.6 the start methods return YES on acceptance, not on start. The analyzer always gets whole frames.
- **Info.plist.** Copy from the Xcode template. Shipping plug-ins use `ProPlugPlugInList` entries with `className`, `displayName`, `group`, `protocolNames = [FxFilter]`, `uuid`, `version`, and `ProPlugDynamicRegistration = false`. Apple: "Use static registration whenever possible."
- **Notarisation.** Developer ID on both targets, Hardened Runtime, `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = YES` on the XPC target. Whether the XPC service must be sandboxed is not settled by the references: Gyroflow sandboxes both targets, FxBrightness only the wrapper, Spectra neither.

## On-Mac checks the spec depends on

| ID | Question | Milestone |
|---|---|---|
| V1 | Installed FCP, Motion, macOS and Xcode versions; newest FxPlug SDK on the Downloads page; does the template build with that Xcode | M0 |
| V2 | What `imagePixelBounds` a filter receives on (a) a Motion group, (b) a Fixed Resolution group, (c) a group inside an FCP title, (d) an FCP clip; do bounds move when text animates | M0 |
| V3 | `imageOrigin` in Motion and in FCP; a known asymmetric test image renders upright in both | M0 |
| V4 | Pixel formats seen in practice (viewer, export, 8-bit projects, HDR projects) | M0 |
| V5 | Premultiplied alpha in and out: semi-transparent test layer over a checkerboard, pass-through and cutout | M1 in host |
| V6 | With `NeedsFullBuffer`, is the input identical when the canvas is zoomed, panned or partly hidden | M0 |
| V7 | Does the output at Half/Quarter resolution and with proxy media use the same document-space bounds as Full | M4 |
| V8 | Do several instances share one XPC process; does the cache survive between renders; what happens after a forced kill | M4 |
| V9 | Does retyping title text in FCP re-render the filter live, without stale frames | M7 |
| V10 | Does FCP show a Mix slider only when published | M7 |
| V11 | Is the push-button selector on the main thread | spike S1 |
| V12 | Locked spike: can `desiredAnalysisTimeRange` return one frame; what frame arrives for a filter on a group inside a title; does `setCustomParameterValue` in `cleanupAnalysis` persist across save/reopen | spike S1 |
| V13 | Is a sandboxed XPC service accepted by both hosts and by notarisation | M0, release |
| V14 | Swift floating-point contraction: does the engine give the same graph hash in Debug and Release | M3 |
| V15 | `scheduleInputs` for Reference Frame geometry: must the current frame be requested too; does the reference-time source arrive for a group, a title and a clip; which timing API calls convert a frame offset to a time | spike S2 |
| V16 | How hosts treat parameters added in a later plug-in version when opening an older document; is a hidden parameter's default stored | M0 |

## Prototype

A fourth agent built a Python prototype of the geometry algorithm and ran six experiments on clean "Tram" stencils: [results](experiments/craquelure/RESULTS.md), [contact sheet](experiments/craquelure/out/e1_contact_tram_seeds1-8.png).

- **Look:** plausible. 6–9 cracks per plate, origins at letter corners and the border, gradual bends, tapered tips. Remaining faults are listed in the results.
- **Resolution:** re-analysing the same stencil at another render size never reproduced the graph bit for bit. UHD against HD, re-rasterised: all origins matched in 8 of 8 seeds, the full structure in 5 of 8. At a quarter of UHD single cracks jumped by up to 10% of the long edge.
- **Motion:** integer-pixel shifts reproduce exactly when the seeding field is anchored to the paint. Sub-pixel shifts changed the structure in 21 of 36 cases.
- **Determinism:** the same input and seed gave a byte-identical graph across runs and processes.
- **Size:** 136–277 vertices at defaults.

These numbers are why the spec separates "one graph drawn at any scale" (exact) from "re-analysis at another scale" (not guaranteed), anchors the analysis frame to the paint, and adds Reference Frame geometry. `scheduleInputs`, which Reference Frame relies on, is documented ("the application will assume that a filter needs only the current frame of its effect source" without it; with it, one source tile per request) but untested here (V15).

## Algorithm findings

- **Use an exact distance transform.** Jump flooding (Rong & Tan 2006) and 8SSEDT (Danielsson 1980) are approximate. Meijster et al. 2000 and Felzenszwalb & Huttenlocher 2012 are exact and linear time; on integer squared distances they are bit-exact by construction. At 1024 px there is no reason to accept approximation or GPU ordering.
- **Closest prior art is batik.** Wyvill, van Overveld, Carpendale, *Rendering Cracks in Batik* (NPAR 2004) grows cracks along the distance-transform gradient until they meet "the edge of the wax or another crack", and recomputes the transform with each new crack as a feature. Following that gradient near an obstacle gives perpendicular arrival without special logic. It seeds in the interior; edge and corner seeding is this project's deliberate difference, justified by the corner singularity.
- **Launch direction.** Perpendicular on smooth edges; at a re-entrant corner the symmetric choice is the bisector (135° from each side). One rule covers both: the inward normal of the mask smoothed at the corner-score radius.
- **Sparseness needs explicit rules.** Paquette, Poulin, Drettakis (GI 2002) reduce stress around existing cracks. A relief zone that suppresses seeds and branches near existing cracks, plus a crack count cap, keeps the pattern sparse.
- **Corner score caveats.** The radius must be under half the narrowest stroke or the disk sees the far side. A boundary pixel centre sits half a pixel inside, so a straight edge reads slightly above 0.5; calibrate the baseline per radius and use tolerant thresholds.
- **Determinism.** clang on arm64 fuses multiply-adds by default and x86-64 does not, and libm results vary by platform. Keep `sin`/`cos`/`atan2`/`pow` out of the geometry path, use integer-hash lattice noise, compile any C with `-ffp-contract=off`, and guard with golden-hash tests. Swift's own contraction behaviour is unverified (V14).
- **Rendering.** One rounded cone (uneven capsule) per segment, sharing the end radius with its neighbour, gives seamless joins with varying width. Combine segments by maximum coverage, not additive blending, or joins and T-junctions double-cover.
- **Vocabulary.** ASTM D661 "cracking" (a break through to the substrate) is the correct term for the reference. Checking is surface-only; alligatoring and mud-cracking are closed-cell networks; craquelure is the conservation term for networks in aged paintings. "Craquelure" stays as the product name.

## Reference list (corrected)

1. Iben H.N., O'Brien J.F. Generating Surface Crack Patterns. Proc. SCA 2006, 177–185; Graphical Models 71(6):198–208, 2009.
2. Martinet A., Galin E., Desbenoit B., Akkouche S. Procedural Modeling of Cracks and Fractures. Proc. SMI 2004, 346–349.
3. Desbenoit B., Galin E., Akkouche S. Modeling cracks and fractures. The Visual Computer 21(8–10):717–726, 2005.
4. Wyvill B., van Overveld K., Carpendale S. Rendering Cracks in Batik. Proc. NPAR 2004, 61–67.
5. Paquette E., Poulin P., Drettakis G. The Simulation of Paint Cracking and Peeling. Proc. Graphics Interface 2002, 59–68.
6. Mould D. Image-Guided Fracture. Proc. Graphics Interface 2005, 219–226.
7. Rong G., Tan T.-S. Jump Flooding in GPU with Applications to Voronoi Diagram and Distance Transform. Proc. I3D 2006.
8. Danielsson P.-E. Euclidean distance mapping. CGIP 14(3):227–248, 1980.
9. Meijster A., Roerdink J., Hesselink W. A general algorithm for computing distance transforms in linear time. Mathematical Morphology and its Applications to Image and Signal Processing, 2000, 331–340.
10. Felzenszwalb P., Huttenlocher D. Distance Transforms of Sampled Functions. Theory of Computing 8:415–428, 2012.
11. Manay S., Cremers D., Hong B.-W., Yezzi A., Soatto S. Integral Invariants for Shape Matching. IEEE TPAMI 28(10):1602–1618, 2006.
12. Pottmann H., Wallner J., Huang Q.-X., Yang Y.-L. Integral invariants for robust geometry processing. CAGD 26(1):37–60, 2009.
13. Williams M.L. Stress singularities resulting from various boundary conditions in angular corners of plates in extension. J. Appl. Mech. 19:526–528, 1952.
14. Bohn S., Pauchard L., Couder Y. Hierarchical crack pattern as formed by successive domain divisions. I. Phys. Rev. E 71, 046214, 2005.
15. Goehring L. Evolving fracture patterns: columnar joints, mud cracks and polygonal terrain. Phil. Trans. R. Soc. A 371:20120353, 2013.
16. Xia Z.C., Hutchinson J.W. Crack patterns in thin films. JMPS 48:1107–1131, 2000.
17. ASTM D660 (checking), D661 (cracking), D772 (flaking) of exterior paints.
18. Bridson R. Fast Poisson Disk Sampling in Arbitrary Dimensions. SIGGRAPH 2007 Sketches.
19. Quilez I. "Voronoi edges" and "2D distance functions", iquilezles.org/articles.
20. Rougier N. Shader-Based Antialiased, Dashed, Stroked Polylines. JCGT 2(2), 2013.
21. Vigna S. splitmix64.c (CC0, 2015). O'Neill M. PCG basic C implementation (Apache-2.0, 2014).
22. Cashman J. jc_voronoi v0.10.2 (MIT), github.com/JCash/voronoi.

Bibliographic details for 13–16 were confirmed from index pages; their content was not read at source.
