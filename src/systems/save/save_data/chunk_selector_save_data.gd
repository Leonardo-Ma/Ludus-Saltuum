class_name ChunkSelectorSaveData
extends Resource

## Latest picks from oldest to newest, may repeat scenes
@export var recent_chunk_scene_uids: Array[String] = []
## Each generated scene once, ordered by last pick from oldest to newest
@export var chunk_scene_recency: Array[String] = []
@export var chunks_since_turn: int = 0
@export var chunks_since_skill_unlock: int = 0
@export var last_skill_score_threshold: int = 0
