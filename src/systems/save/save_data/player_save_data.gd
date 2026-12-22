class_name PlayerSaveData
extends Resource

@export var score: int = 0
@export var gold: int = 0

## Values from EasterEgg.NAME_PERSISTENT_IDS
@export var found_easter_egg_ids: Array[StringName] = []

@export var health: int = 0

@export var unlocked_skill_ids: Array[StringName] = []

@export var acquired_cosmetic_ids: Array[StringName] = []
## Equipped cosmetic IDs, one per slot
@export var equipped_ids: Array[StringName] = []
