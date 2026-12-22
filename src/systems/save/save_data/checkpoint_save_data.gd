class_name CheckpointSaveData
extends Resource

const WORLD_CHECKPOINT_KEY: int = -1

## -1 for world checkpoints, 0 or greater for stable chunk keys
@export var checkpoint_chunk_key: int = WORLD_CHECKPOINT_KEY

## World transform for world checkpoints, relative to chunk origin otherwise
@export var checkpoint_local_transform: Transform3D = Transform3D.IDENTITY

@export var has_checkpoint_position: bool = false
