class_name LevelChunk extends Node3D

## Base class for all procedural level chunks

enum Difficulty {
	EASY = 0,
	MEDIUM = 1,
	HARD = 2,
}

@export_category("Availability")
## Chunk selectable only once score reaches this value
@export_range(0, 10000, 1, "or_greater", "suffix:score") var min_score: int = 0

@export_category("Difficulty")
@export var difficulty: Difficulty = Difficulty.EASY
@export var score_multiplier: float = 1.0

@export_category("Features")
@export var features: Array[ChunkFeature.Feature] = []

@export_category("Skills")
@export var unlocks_skill: SkillDefinition
@export var required_skill: Array[SkillDefinition] = []

@onready var exit_trigger: Area3D = %ExitTrigger
@onready var entrance_trigger: Area3D = %EntranceTrigger

## Logical position in chunk sequence, world_seed + chunk_key reproduces chunk_seed deterministically
var chunk_key: int = -1
## Player already beat and received points (Prevent backtracking)
var is_scored: bool = false


func _ready() -> void:
	assert(%ExitTrigger != null, "ExitTrigger missing in " + self.name)
	assert(%EntranceTrigger != null, "EntranceTrigger missing in " + self.name)
	assert(name != "LevelChunk", scene_file_path + " this level owner node's name wasn't changed from default template")
