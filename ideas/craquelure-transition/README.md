# Craquelure transition

**Status:** Inbox · **Updated:** 2026-12-06

A video transition in which clip A cracks like old paint: hairline cracks spread from a few starting points, thicken and lengthen, new starting points keep appearing, and the cracks widen until clip B has replaced A.

## Problem and current workaround

Owner idea from 2026-12-06: use craquelure as a transition, with cracks that grow longer and thicker and new centres that cracks start from. No workflow problem is recorded yet; this is a look to explore. Where it would live (an editor plug-in, a standalone matte generator, a website effect) is not decided.

## Possible solution

The [browser prototype](prototype.html) shows the look. Open the file directly; it needs no server. It is also published privately as an artifact: <https://claude.ai/artifact/92HutscWRWEKR57Lgo9oan>.

How the prototype works:

- **Network first, frames second.** The whole crack network is simulated once from a pattern number. Every point is stamped with the step at which it appears. A frame is drawn only from the progress value, so the transition scrubs in both directions and repeats exactly.
- **Growth rules.** Each starting point sends out 3 to 5 cracks. A crack wanders, stops when it meets another crack, and throws side cracks at roughly right angles. Starting points arrive at shrinking intervals. Late in the growth, small extra starting points open in the largest untouched patches.
- **Widening.** Width depends on a crack's age and depth in the branching. From about 40% progress every crack widens until the frame is covered; young cracks lag behind old ones. The final width comes from the measured largest gap, so full coverage at the end is guaranteed rather than tuned.
- **Matte view.** The same frames as white on black.

The smallest useful version might be a matte generator: choose pattern, starting points, length and frame size, export a matte clip, and use it as a wipe in an editor. That avoids committing to one editor's plug-in format.

## Evidence and open questions

Measured on 2026-12-06 in headless Chromium with software rendering, canvas 920 px wide:

- Network generation plus one frame: about 100 to 125 ms for 1, 8 and 24 starting points.
- Slowest frames: about 50 to 70 ms, between 60% and 90% progress. Not checked on a phone or with GPU rendering.
- Revealed area for 8 starting points: 2% at 40%, 16% at 60%, 84% at 80%, 98.6% at 90%, 100% at 99%.

Assumptions, not checked:

- That a matte clip is a practical way to use this in Final Cut Pro, Resolve or Premiere.
- That a shader version (one precomputed reveal-time image, thresholded per frame) would give the same look in real time. The prototype redraws strokes each frame instead.

Open questions:

- Where should it live, and for which editor first?
- Should the paint only vanish, or should flakes lift, curl or fall?
- Is it one transition or a family (dried mud, ice, glass) sharing the same growth code with different rules?

## Next investigation

Export the matte from the prototype as an image sequence and try it as a wipe in one owner-chosen editor on real footage. Worth pursuing if the wipe holds up at 25 fps on a cut the owner would actually use; park it if the matte route is clumsy and only a native plug-in would do.

## Related material

- [Prototype](prototype.html)
