class_name ChunkData
extends RefCounted

## Helper definition to cache chunk layout data at startup without constantly instantiating

## Already loaded by ChunkCatalog, instantiated directly
var scene: PackedScene
var scene_path: String
## Resource UID text, stable persistence key independent of _all_chunks ordering
var scene_uid: String = ""

var entrance_transform: Transform3D

var height_shift: float = 0.0
var is_turn: bool = false

var features: Array[ChunkFeature.Feature] = []

var required_skill: Array[SkillDefinition] = []
var unlocks_skill: SkillDefinition

var min_score: int = 0
