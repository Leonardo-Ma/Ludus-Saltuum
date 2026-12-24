# Project Organization

## Top-level layout

| Folder | Contents |
| --- | --- |
| `src/entities/` | Anything that acts: player, enemies, AI, vehicles, shared components, animation |
| `src/environment/` | Levels and world mechanics (checkpoints, collectibles, platforms, portals...) |
| `src/systems/` | Game-wide systems with no world presence (audio, save, achievements, procedural generation, shader warmup) |
| `src/globals/` | Cross-cutting services used everywhere and owned by no single system or feature |
| `src/ui/` | Every screen UI scene and script (enforced by `no-screen-ui-outside-ui` pre-commit hook) |
| `src/steam/` | Platform adapters |
| `src/sound/` | Audio asset libraries only (`music/`, `sfx/`, `ui/`) |
| `src/icons/` | Icons for editor, script and UI use |
| `src/art_assets/` | Achievement images, game icon, source and marketing art, with `.gdignore` only in non-runtime subfolders |
| `addons/` | Editor plugins and third-party SDKs |
| `tests/` | Automated tests and playground fixtures, never exported |
| `tools/` | Editor-only tooling (`tools/import/` holds import scripts), never exported |
| `docs/` | Project documentation, never exported |

## Feature co-location

- Everything a feature owns lives in one folder: scene, scripts, resources, feature-only autoloads, save controller
- Feature save controllers are internal children created by their feature autoload, never autoloads themselves (`CheckpointManager` owns `CheckpointSaveController`)
- Example: `src/environment/mechanics/checkpoint/` holds `checkpoint_manager.gd` and `checkpoint_save_controller.gd`
- Example: `src/systems/shader_warmup/` holds `shader_warmup.gd` with its scenes
- Shared base classes and components live at lowest folder containing every user
  - `src/entities/aggressive_entity.gd`: base of `PlayerEntity` and `NPCEntity`
  - `src/entities/components/vfx_controller.gd`: used by player and enemies
- Mechanic with world presence keeps logic and scene together in `src/environment/mechanics/<mechanic>/` (`torch/`, `environment_zone/`, `platform/disappearing/`)
- Level-only content with no own script stays in `src/environment/levels/assets/`
- Hazards share one category: `src/environment/mechanics/hazard/` (`spikes/`, `spinner/`)

## No catch-all folders

- No `helpers/` folders in `src/`: file goes beside its single user, or to nearest `shared/` folder when reused (`tests/helpers/` holds suite fakes and fixtures only)
- Framework base classes go to `core/` (`src/entities/ai/goap/core/`, `src/entities/animation/core/`)
- Entity and player components go to `components/` (`src/entities/components/`, `src/entities/player/components/`)
- Reusable UI goes to `src/ui/shared/` (`ui_button.gd`, `prompt_icon.tscn`, `gold/`, `score/`)

## Data grouped by domain

- Resource scripts and their `.tres` instances live together by domain, never split into `data/` and `resources/` by type
- Domain with many `.tres` instances may group them in subfolder holding only `.tres` (`src/entities/enemies/resources/`, `src/entities/animation/resources/`)
- Example: `src/entities/cosmetics/`, `src/entities/equipment/`, `src/entities/characters/`

## Systems

- Path pattern: `src/systems/<system>/<subdomain>/`
- System root holds its entry points (autoloads, facades), subdomains hold internals
- Example: `src/systems/save/` holds `save_manager.gd`, subdomains `cloud/`, `serialization/`, `storage/`, `thumbnail/`, `world_state/`
- System-owned autoloads stay with their system (`SaveManager`, `ChunkManager`, `Achievements`), not in `src/globals/`
- Components only their system uses are internal children created in code with `Node.INTERNAL_MODE_BACK`, not autoloads (`GameLoadManager` under `SaveManager`, `MusicCoordinator` under `MusicController`)

## Audio

- Game-wide audio service (buses, music direction, playlists) is a system: `src/systems/audio/`, like `save/` and `achievements/`
  - `audio_manager.gd`, `looping_audio_emitter.gd`, `default_bus_layout.tres` at root
  - `music/` holds music controller, coordinator, catalog and `playlists/`
- Feature audio behaviour is a component of its feature (`src/entities/components/entity_combat_audio.gd`, `src/entities/vehicles/vehicle_audio_controller.gd`)
- Raw sound files are asset libraries in `src/sound/`, like `src/art_assets/` and `src/ui/assets/`
- Reason: moving every audio file into `src/sound/` would pull feature components out of their features and mix code with assets

## Globals

- `src/globals/` holds cross-cutting services: application state, input, settings, gameplay clocks, event buses, `Groups` constants
- Grouped by concern: `application/`, `events/`, `gameplay/`, `input/`, `settings/`
- Data resources owned by global service live beside it (`settings/*_settings.gd` beside `settings_manager.gd`)
- Anything only one system or feature uses belongs to that system or feature instead

## Platform adapters

- Platform SDK access stays in `src/steam/`
- Only `src/steam/steamworks_desktop.gd` touches `Steam` singleton (enforced by `no-steam-singleton-outside-steamworks` pre-commit hook)
- Platform backends implement system contracts (`steam_cloud_save_backend.gd`, `steam_achievement_backend.gd`), so systems name Steam backend only where they create it (`Achievements`, `SaveManager`) and use contract everywhere else
- Systems reach other platform features through `SteamWorks` facade

## Asset folders vs code folders

- Imported third-party asset packs live in dedicated asset folders, named after author or pack, and hold no game scripts
  - `src/art_assets/`, `src/icons/`, `src/environment/assets/`, `src/ui/assets/`, `src/entities/meshes/`, `src/sound/music/`, `src/sound/sfx/`, `src/sound/ui/`
- Game scripts and scenes live in code folders, referencing assets by UID
- Feature-specific assets made for project may live in feature folder
- Editor import scripts live in `tools/import/` and are referenced from `.import` files by UID

## Docs inside Godot

- `docs/diagrams/` stays importable so `##` doc comments can show diagrams in editor help (`## [img]res://docs/diagrams/saving/saving.drawio.png[/img]`)
- Never add `.gdignore` to `docs/` root or `docs/diagrams/`; every other `docs/` subfolder has its own `.gdignore`
- Exports exclude `docs/*`, so diagrams never ship

## Tests stay out of release

- Exports exclude `tests/*`, `tools/*` and editor-only addons (`isolated_test_runs`, `entity_placement_ids`, `GDQuest_GDScript_formatter`)
- Local exports go to `build/`, with generated files ignored by Git and the entire folder hidden from Godot by `.gdignore`. Create destination directories before command-line exports and override the output path when exporting directly to Steam ContentBuilder
- No production file references `tests/` or `addons/isolated_test_runs/`
- Startup tests are launched by Isolated Test Runs editor plug-in on main scene runs, never by a node in a shipped scene
- Layout:
  - `tests/test_*.gd`: suites, discovered non-recursively
  - `tests/runner/`: `TestRunner`, `unit_tests.tscn`, `ProjectTest`, `startup_test_profile.gd`
  - `tests/playground/`: playground scene, fixtures, encounters, smoke test, `grapple/`
  - `tests/helpers/`, `tests/config/`: suite fakes, isolated profile
  - `tests/saves/`: frozen supported save snapshots

## File naming

- File name is `snake_case` of its `class_name` (`ReturnCheckpointIndicator` → `return_checkpoint_indicator.gd`)
- Exemption: scene root script takes its scene's name
- All file and folder names lower case (enforced by `check-filenames-are-lowercase` pre-commit hook)
- Moving or renaming file: move `.gd` with its `.gd.uid` so UID stays the same

Accepted exceptions:

| File → class | Reason |
| --- | --- |
| `player.gd`→`PlayerEntity`, `car.gd`→`PlayerCar`, `tornado.gd`→`WindTube`, `spikes.gd`→`SpikeHazard`, `hud.gd`→`HUDView`, `menus.gd`→`MenusView`, `overlays.gd`→`OverlaysView`, `ui.gd`→`UIView`, `cosmetics_menu.gd`→`CosmeticsMenuView`, `pause_menu.gd`→`PauseMenuView`, `gold.gd`→`GoldView`, `score.gd`→`ScoreView`, `playground.gd`→`GameplayPlayground`, `healthbar.gd`→`HealthbarView` | Scene root scripts |
| `active_skills/{dash,double_jump,feather_fall,fireball}_skill.gd` → `Player*Skill` | `player_` prefix repeats folder; `double_jump` matches frozen skill id |
| `pause_menu/cosmetics_button.gd` → `PauseCosmeticsButton` | `pause_` prefix repeats folder |
| `playstation_icon_map.gd`→`PlaystationMap`, `xbox_icon_map.gd`→`XboxMap` | File name is clearer; class is the deviation |
| `vfx/elemental_magic_fx/*` → `VFX*BB` | Vendor code keeps upstream names |
| `*_3d.gd` → `*3D` | Godot convention (`node_3d.gd`) |

Not moved:

- `src/entities/base_humanoid_{bone_map,character_rig}`, `base_skeleton_profile_humanoid.tres`: animation `.glb.import` files embed their paths, so moving them forces reimport of every animation library
- `src/ui/menus/credits_menu/data/` and `resources/`: split by type, but merging them touches about 55 files with no functional gain

## Frozen save IDs

Saves are JSON and store no `res://` paths, so save scripts move freely. Easter egg enums are saved through `EasterEgg.NAME_PERSISTENT_IDS`. Equipped cosmetics store their unique cosmetic IDs and resolve slots from their catalog assets:

- Enum members rename or reorder freely, shipped IDs never change or get reused
- `tests/test_save_migration.gd` lists shipped and retired IDs and fails when one changes or disappears
- `SaveSnapshotCodec` reads stored value properties from each save Resource for both encoding and decoding. Root Resources become separate sections and nested Resources become nested JSON objects, with save version and preview handled separately. Serialized field names match save Resource property names unless overridden by `FIELD_SERIALIZED_NAMES`. To preserve saved values after renaming a property, add a mapping from its new property name to its original serialized name in the corresponding section, using slash-separated section paths for nested Resources
- Added properties and optional sections use current Resource defaults when missing. `REQUIRED_SECTIONS` identifies mandatory gameplay sections independently of discovered Resource properties. Save section Resources must be initialized. Unrecognized fields and sections retain their encoded values through reads, autosave captures, name edits and cloud conflict copies. Known properties take precedence when writing. `SaveSnapshotCodec.RETIRED_FIELDS` declares permanently retired serialized names by section path and excludes them from reads and writes. Existing values still undergo type validation, and gameplay invariants are validated separately
- Snapshot decoding collects missing fields and their defaults, preserved unknown fields and invalid values as diagnostics. Codec, local store and repository return `SaveReadResult`. `SaveManager` reports rejection details even when an older snapshot successfully loads. Startup recovery reports decoding diagnostics before discarding interrupted writes. Catalog indexing, write verification and cloud inspection do not log decoding diagnostics
- `PersistentState` follows the same policy for entity fields, using its declared defaults and applying only known fields. `WorldSaveController` prunes default-valued fields and empty records when restoring registered placements. Unknown fields and unloaded placements retain their saved data. Keep field names stable to preserve existing values across gameplay script renames
- `tests/saves/` contains snapshots for each supported schema version, named `vN.sav`. Tests require a fixture for every supported version, including `SaveSchemaMigration.CURRENT_VERSION`, read them without regenerating them and verify restored gameplay. Freeze fixtures at release. Before release, update the current fixture for schema changes without increasing the version. Compatible property changes need no new fixture
- `tests/test_save_migration.gd` independently checks that each stored Resource property appears in the serialized document and round-trips a nondefault value. Add one sample by stable serialized name for properties absent or default-valued in the frozen fixture. Keep sample names stable and declare intentional removals in `SaveSnapshotCodec.RETIRED_FIELDS`
- Increase `SaveSchemaMigration.CURRENT_VERSION` for incompatible released schema changes that require data transformation, including changes to known field semantics or values that older builds would discard. Independently compatible new properties use defaults without a version bump or migration. Older builds reject newer versions and protect them from overwrites during local saves and cloud sync. Builds supporting unknown-field preservation retain unrecognized properties when saving, including nested properties
- Register one `SaveSchemaMigration` step per source version for incompatible transformations, preserving existing saved values and keeping released steps independent of current Resource defaults. Present fields must pass type validation after migration
- Freeze a complete `vN.sav` for each new schema version. Frozen fixtures must decode without unknown fields and preserve every previous serialized field after declared migrations, including nested sections. New fields are allowed automatically, and removed fields must be declared in `SaveSnapshotCodec.RETIRED_FIELDS`. Retired names cannot be reused. Independently test expected values for each migration, including preservation of unrelated data
- Renaming a shipped persistent ID or changing persisted data semantics requires a version bump and migration when an incompatible transformation is needed to preserve existing values. Property names can evolve independently of their serialized names through the mapping above
- Migrations operate only on parsed JSON in memory. Reads preserve original local and cloud bytes for reconciliation and recovery
- Previously selected chunk scene UIDs, stable chunk keys and local checkpoint transforms govern route restoration. Changes to future chunk selection do not require a version bump. Incompatible changes to persisted chunk identity or route data use normal save schema migration
- Incompatible save reset uses a new local and cloud file namespace, including retirement index
