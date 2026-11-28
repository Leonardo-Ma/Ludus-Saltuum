@tool
class_name EnemyDefinition
extends Resource

## Shared configuration for a humanoid enemy variant

@export var character: CharacterEntityAsset:
	set(value):
		character = value
		emit_changed()
@export var ai_config: AIConfig
@export var animation_profile: AnimationProfile

@export_category("Stats")
@export var health: Health
@export var movement: Movement
@export var attack: Attack
## Optional projectile configuration for ranged attacks
@export var projectile_attack: ProjectileAttack

@export_category("Loadout")
@export var weapons: Array[WeaponAsset] = []:
	set(value):
		weapons = value
		emit_changed()
@export var randomize_weapon: bool = false
