# Recorded Foley revision (27.12.2026)

22 edited game SFX in the 5 recorded cue families are based on freely reusable CC0 sound effects, not music. All original gameplay durations, asset paths, event hooks and voice pools remain unchanged.

| Cues | Author / source | Files used |
| --- | --- | --- |
| step, step_wood | Kenney, [Impact Sounds](https://kenney.nl/assets/impact-sounds), CC0 | footstep_concrete_000–004.ogg, footstep_wood_000–003.ogg |
| step_metal | Kenney, Impact Sounds, CC0 | footstep_concrete_000–003.ogg + impactMetal_light_000–003.ogg |
| step and step_gravel | TinyWorlds, [Different steps on wood, stone, leaves, gravel and mud](https://opengameart.org/content/different-steps-on-wood-stone-leaves-gravel-and-mud), CC0 | stone01.ogg, gravel.ogg, layered with Kenney concrete |
| shot | unfa, [Weapons_Handun_Shot](https://freesound.org/people/unfa/sounds/565130/), CC0 | public high-quality audio preview for the originally published game sound |
| shot variants | morganpurkis [399268](https://freesound.org/s/399268/), okieactor [415912](https://freesound.org/s/415912/), freemusicpromo [512942](https://freesound.org/s/512942/), CC0 | short, public audio effects layered at low level beneath the unfa game cue |

Kenney and TinyWorlds assets acquired through the [CC0 audio mirror with source records](https://github.com/Mcamento8/open-game-sfx-index/blob/main/SOURCES.md). The reviewed source license is CC0 1.0; no voices or generative-training uses involved.

Edited with offline 32 kHz mono conversion, tonal filtering, transient alignment, gentle pitch variation, fade and peak balancing. Reproducible optional processing code: tools/edit_foley.py (requires Python, NumPy, SciPy, FFmpeg and the named CC0 sources in a source directory). The runtime uses the existing audio catalog and no extra dependency. tools/bake_audio.gd skips these recorded families so procedural regeneration does not overwrite them.