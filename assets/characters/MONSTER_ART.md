# Original Samozbor creature models

Created in Blender 4.3 for the GGD project on 27 December 2026. Original meshes,
materials and transform-based joint animation; no external creature assets were
used. Rebuild: `blender -b --python tools/model_monsters.py -- assets/characters`
(the script also writes editable .blend sources; the shipped game uses only GLB).

| Asset | Visual design | Mesh polygons |
|---|---|---:|
| lamp_lore.glb | Dark hunched body, asymmetrical dragging limbs, fused electrical cabinet, copper wire, broken glass tubes, pale glowing eyes | 1530 |
| slime_lore.glb | Purple pulsing mass with irregular lobes, embedded rag scraps and blisters | 1682 |
| fused_lore.glb | Shallow grey-brown concrete relief, embedded human face, reaching arms | 574 |
| mushroom_lore.glb | Bloated sectarian in torn clothes with large dorsal spore sacs and fungal growth | 2618 |
| possessed_lore.glb | Distorted human silhouette, dark clothes, crusted slime armor | 910 |
| mutant_lore.glb | Deformed humanoid with long arms, skin growth and broken spinal silhouette | 942 |

All use five animation clips: idle, walk, run, attack, death. Fixed and amorphous
species have distinct animations rather than human walk cycles. ActorVisual
imports and normalizes scale; gameplay collisions are independent of art.
Poveryev and the supply managers' previous models are unchanged.
