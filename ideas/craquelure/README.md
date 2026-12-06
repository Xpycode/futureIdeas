# Craquelure

> **Moved 2026-12-06.** Craquelure is now its own project: [Xpycode/Craquelure](https://github.com/Xpycode/Craquelure) (private), local folder `/Users/sim/ProgrammingProjects/1-macOS/FCP-Plugins/Craquelure`. That repository holds copies of these documents and is canonical from here on; this folder is kept as the research record and is no longer updated.

**Status:** Moved to own project · **Updated:** 2026-12-06

An FxPlug 4 filter for Motion and Final Cut Pro that grows sparse, tapered paint cracks on a stencil layer, procedurally and live, from whatever text is typed.

## Problem and current workaround

The owner wants a sun-damaged sprayed-stencil look (reference: a cracked red "Tram" plate on a wall) as an FCP title with editable text. Existing options do not give it: Pixel Film Studios Shatter makes tumbling 3D shards, hand-drawn masks are static, and Motion's cellular filters make closed cells, not open tapered cracks.

## Possible solution

A filter that analyses the layer's alpha, seeds cracks at stencil corners and edges, grows them as directed paths, and reveals them with Growth and Opening controls. Delivered as an FCP title template and an effect for opaque footage. Full proposal in the [spec](SPEC.md); the owner's original text is the [handoff](HANDOFF.md).

## Evidence and open questions

- Platform claims checked against Apple's documentation and shipping plug-in source, not on a Mac. Main corrections: the handoff's versions are one generation behind, a filter's input is not the canvas, and row order differs between Motion and FCP. [Source check](../../research/2026-12-06-craquelure-verification.md).
- A Python prototype produces a plausible look and shows that re-analysing at another resolution, or after a sub-pixel move, can re-route single cracks. [Results](../../research/experiments/craquelure/RESULTS.md).
- Open: whether single-frame analysis (Locked geometry) and reference-time inputs work in an FCP title. Both are spikes in the spec.

## Next investigation

On the owner's Mac: build the pass-through plug-in (M0), record its host checks, then run spikes S1 (Locked) and S2 (Reference Frame). The Locked decision for v1 follows S1.

## Related material

[Spec](SPEC.md) · [Handoff](HANDOFF.md) · [Source check](../../research/2026-12-06-craquelure-verification.md) · [Prototype](../../research/experiments/craquelure/RESULTS.md) · [Decision](../../DECISIONS.md#2026-12-06--craquelure-personal-build)
