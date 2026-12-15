@tool
class_name CharacterEntityAsset
extends Resource

## Character mesh and classification for humanoid entities

enum CharacterType {
	PLAYER = 0,
	FRIENDLY = 1,
	ENEMY = 2,
}

@export var character_mesh: PackedScene:
	set(value):
		character_mesh = value
		emit_changed()
@export var character_type: CharacterType = CharacterType.PLAYER
