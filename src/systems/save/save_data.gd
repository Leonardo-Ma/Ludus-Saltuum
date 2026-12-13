class_name SaveData
extends Resource

## Data to be persistent, one resource per save slot

const CURRENT_VERSION: int = 4
## Godot omitted save_version from version 2 text resources when it matched the export default
const LEGACY_IMPLICIT_VERSION: int = 2

## Version 2 text saves may omit this field and use the legacy import default
@export var save_version: int = CURRENT_VERSION
@export var slot_index: int = 0
@export var is_auto_save: bool = false
## Legacy manual destination for this run; -1 for saves written before this field existed
@export var manual_slot_index: int = -1
@export var save_timestamp: int = 0
@export var play_time_seconds: float = 0.0
## Preserves names serialized by older builds
@export var display_name: String = ""
## Orders playthrough name edits independently of gameplay progress
@export_storage var display_name_modified_at_usec: int = 0
## Orders edits to snapshots with matching gameplay timestamps
## Advances with gameplay captures so saves remain ordered after clock rollback
@export var save_modified_at_usec: int = 0
@export var playthrough_id: int = -1
## Zero for legacy manual saves, one through five for timed autosaves, six for recovery
@export var auto_save_number: int = 0
## Identifies the original cloud snapshot when this recovery copy was forked
@export var cloud_conflict_source: String = ""
## Optional WebP preview for this gameplay snapshot
@export_storage var thumbnail_webp: PackedByteArray

@export var player: PlayerSaveData = PlayerSaveData.new()
@export var world: WorldSaveData = WorldSaveData.new()
@export var chunks: ChunkSaveData = ChunkSaveData.new()
@export var checkpoint: CheckpointSaveData = CheckpointSaveData.new()
