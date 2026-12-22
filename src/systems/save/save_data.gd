class_name SaveData
extends Resource

## Data to be persistent, one resource per save slot

@export var save_timestamp: int = 0
@export var play_time_seconds: float = 0.0
## Player-written playthrough name
@export var display_name: String = ""
## Orders playthrough name edits independently of gameplay progress
@export_storage var display_name_modified_at_usec: int = 0
## Orders edits to snapshots with matching gameplay timestamps
## Advances with gameplay captures so saves remain ordered after clock rollback
@export var save_modified_at_usec: int = 0
@export var playthrough_id: int = -1
## One through five for timed autosaves, six for recovery
@export var auto_save_number: int = 0
## Identifies the original cloud snapshot when this recovery copy was forked
@export var cloud_conflict_source: String = ""
## Optional WebP preview for this gameplay snapshot
@export_storage var thumbnail_webp: PackedByteArray
## Unrecognized JSON fields retained across captures and cloud conflict copies
@export_storage var unknown_fields: Dictionary[String, Variant] = { }

@export var player: PlayerSaveData = PlayerSaveData.new()
@export var world: WorldSaveData = WorldSaveData.new()
@export var chunks: ChunkSaveData = ChunkSaveData.new()
@export var checkpoint: CheckpointSaveData = CheckpointSaveData.new()


func get_slot_index() -> int:
	return SaveCatalog.auto_slot_id(playthrough_id, auto_save_number)
