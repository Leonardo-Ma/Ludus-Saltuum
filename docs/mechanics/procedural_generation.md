# Procedural Generation

![Procedural Generation Diagram](../diagrams/procedural_generation/procedural_generation.drawio.png)

## Deterministic generation;
- Aim for everything to be deterministic, your save system is your friend;
- Use hashes to generate a **world seed**, use the world seed as reference for other generators;
- Usually have a specific defined order of generation;

```
Example:
Generate a world_seed hash, then:
terrain_seed = hash(world_seed, "terrain") => Terrain RNG
biomes_seed  = hash(world_seed, "biomes")  => Biome RNG (BiomesGenerator)
town_seed    = hash(world_seed, "towns")   => Town RNG (TownsGenerator)
cave_seed    = hash(world_seed, "caves")   => Cave RNG (CavesGenerator)
enemies_seed = hash(world_seed, "enemies") => Enemy RNG   (EnemiesGenerator)
loot_seed    = hash(world_seed, "loot")    => Loot RNG (LootGenerator)
```
```
Or for open world chunk based (so you can generate any chunk in any order):
chunk_seed = Hash(
    world_seed,
    chunk_x,
    chunk_y,
    generation_stage
);
```
- Then use deterministic noise function (Perlin...) / seeded Pseudorandom Number Generator (PRNG) to guarantee the same input = same output.
- Optionally, only save what the player changed in the world. Like if a boss in certain place is killed, save its id with a boolean (dead = true).

## Chunk seam rules
Next chunk's `EntranceTrigger` is snapped onto previous chunk's `ExitTrigger`, so any exit can meet any entrance. Every chunk follows same rules on both sides, then no pair clips and every jump is possible with normal jump. Distances are measured from trigger, Z along travel direction

| Rule | Exit side | Entrance side |
|---|---|---|
| Solids | end before Z -2.5 | start after Z -2.4 |
| Solids over 15 m below trigger | end before Z 6 | start after Z 6.1 |
| Walkable edge on center line | Z -5 to -2.5 and Y -5 to -0.5, or Z -7.5 to -5 and Y -2.5 to -0.5 | Z -2.4 to -0.5 and Y -7 to -3 |
| Free air for jump, as wide as player | from edge to seam, up to Y 3.5 | from seam to edge, up to Y 3.5 |
| Ground to land on | - | from Z 0 to 3, 1.5 m to each side |
| Respawn point | - | player fits at trigger |
| Gravity at takeoff edge | normal or lower | - |

- Limits live in `tests/helpers/chunk_seam.gd`, `tests/test_chunk_seams.gd` checks every chunk of catalog and names chunk, side and measured value when one breaks them
- To fix a chunk, move its trigger. Platforms usually stay
- Same suite makes real player do hardest allowed jumps, so it also fails when speed, jump or gravity change too much
- Exit that needs level mechanic (launch pad, wind column, low gravity...) goes into `create_special_exits()` in same helper. `tests/test_chunk_special_exits.gd` plays it onto hardest and nearest landing
- Only neighbor chunks are covered, and only solids. Decoration without collision may still overlap
