# Period surface art

Original deterministic texture artwork generated for GGD by `tools/bake_period_textures.py` (Python + NumPy). No external image assets or licenses involved. The game project owns these 19 new 512 x 512 RGB PNGs.

- Wall art: ochre and sage patterned wallpaper, faded two-tone teal and blue enamel, clinical and kitchen tile, concrete panel, industrial sheet metal, rusty metal and soot.
- Floors: terrazzo, parquet mosaics, wood planks, linoleum, bath tile, cold-room tile, workshop concrete, storage concrete and ruined concrete.
- Glass blocks: procedural green cast glass with mortar, thick raised-looking edges and rippled center. One material on an ordinary full wall mesh, no per-block geometry, no extra refraction pass. Still occludes flashlight via its separate shadow caster and retains its original physics collider. Camera reveal fades the material as with other walls.

Old wall textures are preserved. WallMaterialLibrary maps their semantic names to the new art with fallback.