class_name SaveData
extends Resource

## Data to be persistent, one resource per save slot

@export var save_version: int = 2
@export var slot_index: int = 0
@export var is_auto_save: bool = false
## Manual destination for this run; -1 for saves written before this field existed
@export var manual_slot_index: int = -1
@export var save_timestamp: int = 0
@export var play_time_seconds: float = 0.0
@export var display_name: String = ""
## Orders edits to snapshots with matching gameplay timestamps
@export var save_modified_at_usec: int = 0

@export var player: PlayerSaveData = PlayerSaveData.new()
@export var world: WorldSaveData = WorldSaveData.new()
@export var chunks: ChunkSaveData = ChunkSaveData.new()
@export var checkpoint: CheckpointSaveData = CheckpointSaveData.new()
