# Original GGD game audio

52 cue categories, 144 mono 32 kHz WAV samples (122 original synthesized clips and 22 edited CC0 recordings), 5 looped ambience/alarm/machine sounds and multiple recorded variants of one-shot events. Original clips were synthesized offline. Footsteps and shot effects were revised with CC0 recordings; see FOLEY_SOURCES.md. No copyrighted music or voices are embedded.

Regenerate intentionally with Godot 4.8:
    godot --headless --path . --script res://tools/bake_audio.gd

Catalog: scripts/audio/audio_catalog.gd. The default Godot WAV importer compresses in-engine copies; AudioManager enables loops on the imported resources. Playback shares the banks and uses bounded player pools rather than synthesizing at startup. The source WAV assets are about 9.8 MB. The 29 new monster cues distinguish electrical ballast/glass/arcing, slime drag/sizzle, concrete scrapes, and spore breathing/bursts. No music or voices.

Sound design and Godot integration adapted from:
- https://github.com/gamedev-skills/awesome-gamedev-agent-skills/tree/main/skills/disciplines/audio-design
- https://github.com/gamedev-skills/awesome-gamedev-agent-skills/tree/main/skills/godot/godot-audio

Master capture in the integration test is stored under .godot/audio_mix_preview.wav, not shipped as a sound asset.