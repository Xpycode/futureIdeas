# Particle system parameters and the Final Cut Pro route for the craquelure transition

**Date:** 2026-12-06 · **For:** [Craquelure transition](../ideas/craquelure-transition/README.md)

The owner asked which options particle systems offer to curve a value and add variety, and named Final Cut Pro as the target. This note records what was found and how the prototype uses it.

## Evidence limits

Every finding below comes from web search summaries of the linked pages. The pages themselves could not be opened from the cloud session: `support.apple.com` and `docs.unity3d.com` did not resolve, and the Apple developer pages returned no body text. Check the names against the installed Motion version before relying on them. Nothing was tested in Motion or Final Cut Pro.

## Three patterns shared by particle systems

**1. A value with a matching randomness.** Apple Motion pairs each main cell setting with a randomness setting: Birth Rate, Life, Speed, Spin and Scale each have one, and a Random Seed fixes the result so it repeats. Scale Randomness is described as the Scale value plus or minus a random amount within the randomness setting. [M1] Trapcode Particular has the same idea (for example Opacity Random, in percent). [P1] Unity offers it as a mode: a setting can be one constant or a random value between two constants. [U1]

**2. A value that changes over a lifetime.** Motion has Scale Over Life and Spin Over Life behaviours with a choice of Rate, Birth and Death Values, or a Custom mini curve editor (Scale also has Natural Scale), plus Opacity Over Life and Color Over Life gradients. [M2] Particular has six over-life curves: Emission Over Parent Life, Velocity, Color, Size, Opacity and Blend Mode. [P1] Unity has modules named Velocity, Limit Velocity, Force, Size and Color over Lifetime, and any such setting can be a curve or a random value between two curves. [U1] [U2]

**3. A shape for where things are born.** Motion's emitter has a Shape (Point by default), an Arrangement for some shapes (outline, tile fill, random fill), and Emission Angle and Emission Range to aim the particles. [M3] Unity has a Shape module for the volume or surface particles come from. [U2]

Two further ideas are useful for flakes:

- **Physics on pieces.** The Shatter effect in After Effects has Rotation Speed, Tumble Axis, Viscosity (how fast pieces slow down) and Mass Variance (how differently large and small pieces move). [A1]
- **An order of release.** Shatter uses a gradient layer and a Shatter Threshold: white areas break away first, black last. [A1]

## How the prototype uses them

| Pattern | Prototype control |
|---|---|
| Value with randomness | Variety sliders on cracks per point, speed, reach, branch angle, thickness, release order, flake life, kick and spin |
| Random seed | Pattern number and New pattern button |
| Value over a lifetime | One-slider curves: arrival of starting points, build-up of side cracks, thickness with crack age, build-up of flake release |
| Size and opacity over life | Size at end of life; fade out over the last part of life |
| Emitter shape and arrangement | Where starting points appear: spread out, centre first, edges first, left to right, top to bottom |
| Shatter physics | Gravity, kick, spin, tumble |
| Shatter gradient | Release order: where it cracked first, top, bottom or centre first |

Not carried over yet: full curve editors (the prototype has one slider per curve), random between two curves, turbulence or wind on flakes, drag, and mass variance.

## The Final Cut Pro route

- A Final Cut Pro transition is a Motion template. A new transition project has two fixed placeholders, Transition A (outgoing clip) and Transition B (incoming clip). Parameters published in Motion appear in the Final Cut Pro inspector and can be keyframed there. Some Motion parameters cannot be published. [M4]
- Custom rendering needs an FxPlug 4 plug-in. FxPlug 4 plug-ins run in their own process outside the host, transitions are written against `FxTileableEffect`, and FxPlug 3 is no longer supported in Final Cut Pro or Motion. The plug-in is prepared for Final Cut Pro by wrapping it in a Motion template. Final Cut Pro for iPad does not support FxPlug 4. [F1] [F2]

Inferences, not checked:

- A matte can only choose between clip A and clip B at each pixel. It cannot move pieces of clip A, so the falling flakes need real rendering: an FxPlug 4 plug-in, or a Motion project that builds them from Motion's own tools.
- The cracks-widening mode needs no moving picture, so a matte clip may be enough for that mode.
- The prototype's design (network computed once from a seed, each frame drawn from progress alone) fits tile-based, out-of-process rendering, because a frame needs no memory of earlier frames.

## Open questions

- Can a Motion-only template do the widening mode from a matte movie, and is that pleasant to use?
- How does an FxPlug 4 transition receive both clips and the progress value? The `FxTileableEffect` reference and the "Rendering in FxPlug" article were not readable from this session.
- Which published parameters would the owner actually want in the Final Cut Pro inspector? Likely far fewer than the prototype shows.

## Sources

- [M1] Apple, Motion User Guide, particle cell controls: <https://support.apple.com/guide/motion/motn7ccaeefa/mac>
- [M2] Apple, Motion User Guide, particle behaviours (Scale Over Life, Spin Over Life): <https://support.apple.com/guide/motion/motn2ffcda42/mac>
- [M3] Apple, Motion User Guide, emitter controls: <https://support.apple.com/guide/motion/motn7ccaece1/mac>
- [M4] Apple, Motion User Guide, create a transition template: <https://support.apple.com/guide/motion/motn141bbb84/mac>
- [U1] Unity, `ParticleSystem.MinMaxCurve`: <https://docs.unity.com/en-us/engine/6000.3/script-reference/unityengine/particlesystem/minmaxcurve>
- [U2] Unity, Particle System module component reference: <https://docs.unity.com/en-us/engine/6000.3/manual/visual-effects/particle-systems/particle-system-modules>
- [P1] Maxon, Trapcode Particular, using curves and particle settings: <https://help.maxon.net/rg/en-us/Content/html/09-Trapcode-Particular-using-curves.html>, <https://help.maxon.net/rg/en-us/Content/html/22-Trapcode-Particular-particle.html>
- [A1] Adobe After Effects CS4 manual, Shatter gradient and physics controls: <https://www.manualsdir.com/manuals/753846/adobe-after-effects-cs4.html?page=583>
- [F1] Apple, migrating FxPlug 3 plug-ins to FxPlug 4: <https://developer.apple.com/documentation/professional-video-applications/migrating-fxplug-3-plug-ins-to-fxplug-4>
- [F2] Apple, preparing plug-ins for use in Final Cut Pro: <https://developer.apple.com/documentation/professional-video-applications/preparing-plug-ins-for-use-in-final-cut-pro>
