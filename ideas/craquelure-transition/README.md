# Craquelure transition

> **Moved 2026-12-06.** Craquelure is now its own project: [Xpycode/Craquelure](https://github.com/Xpycode/Craquelure) (private), local folder `/Users/sim/ProgrammingProjects/1-macOS/FCP-Plugins/Craquelure`. That repository holds copies of these documents and is canonical from here on; this folder is kept as the research record and is no longer updated.

**Status:** Moved to own project (later track) · **Updated:** 2026-12-06

A video transition for Final Cut Pro in which clip A cracks like old paint: hairline cracks spread from a few starting points, thicken and lengthen, new starting points keep appearing, and the paint flakes off until clip B has replaced A.

## Problem and current workaround

Owner idea from 2026-12-06: use craquelure as a transition, with cracks that grow longer and thicker and new centres that cracks start from. The owner then chose Final Cut Pro as the target, asked for flakes as well as widening cracks, and asked for particle-system style options to curve values and add variety. No workflow problem is recorded yet; this is a look to explore.

## Possible solution

The [browser prototype](prototype.html) shows the look. Open the file directly; it needs no server. It is also published privately as an artifact: <https://claude.ai/artifact/92HutscWRWEKR57Lgo9oan>.

How the prototype works:

- **Network first, frames second.** The whole crack network is simulated once from a pattern number. Every point is stamped with the step at which it appears. A frame is drawn only from the progress value, so the transition scrubs in both directions and repeats exactly.
- **Growth rules.** Each starting point sends out a few cracks. A crack wanders, stops when it meets another crack, and throws side cracks. Late in the growth, small extra starting points open in the largest untouched patches.
- **Flakes.** Every patch of paint closed off by cracks becomes one flake. A flake lets go no earlier than the moment its last edge has cracked, then moves by a closed formula of the time since release: kick, gravity, spin, tumble, size and fade. All flakes are gone by the end.
- **Widening.** The other mode widens every crack until the frame is covered. The final width comes from the measured largest gap, so full coverage is guaranteed rather than tuned.
- **Controls.** Each setting has a value and, where it helps, a variety amount and a one-slider curve. The [research note](../../research/2026-12-06-craquelure-particle-parameters.md) maps them to Apple Motion, Unity, Trapcode Particular and After Effects Shatter.
- **Matte view.** The same frames as white on black.

## Evidence and open questions

Measured on 2026-12-06 in headless Chromium with software rendering, canvas 920 px wide, default settings:

- Building the network and flakes plus one frame: about 190 to 200 ms. The default pattern has 1,185 cracks and 1,367 flakes.
- Slowest frames: about 47 ms in flake mode and 57 ms in widening mode. Not checked on a phone or with GPU rendering.
- Revealed area in flake mode: 2.5% at 40% progress, 23% at 60%, 72% at 80%, 90% at 90%, 99.3% at 99%.
- Eleven setting changes (placement, reach, no side cracks, one starting point, branch angle, wander, speed, release order, flake life, late start, widening mode) ran without errors and ended between 99.0% and 100% revealed at 99.5% progress.

Assumptions, not checked:

- That falling flakes need an FxPlug 4 plug-in wrapped in a Motion template, because a matte cannot move pieces of clip A. See the [research note](../../research/2026-12-06-craquelure-particle-parameters.md#the-final-cut-pro-route).
- That the widening mode could ship as a matte clip inside a Motion-only template.

Open questions:

- Motion-only template first, or straight to an FxPlug 4 plug-in?
- Which few settings should be published to the Final Cut Pro inspector?
- Is it one transition or a family (dried mud, ice, glass) sharing the same growth code with different rules?

## Next investigation

On a Mac with Motion: build a transition template that uses an exported matte of the widening mode, and note what Motion can and cannot do with it. Worth pursuing as a plug-in if the look holds up on real footage at 25 fps; park it if neither route gives a result the owner would use on a real cut.

## Related material

- [Prototype](prototype.html)
- [Particle parameters and the Final Cut Pro route](../../research/2026-12-06-craquelure-particle-parameters.md)
