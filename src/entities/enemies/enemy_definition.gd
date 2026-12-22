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

@export_category("Guard")
## Full horizontal arc
@export_range(0.0, 360.0, 0.1, "suffix:°") var guard_arc_degrees: float = 120.0
@export_range(0.0, 100.0, 0.1, "suffix:%") var block_chance_percent: float = 0.0:
	set(value):
		block_chance_percent = value
		emit_changed()
@export_range(0.0, 100.0, 0.1, "suffix:%") var parry_chance_percent: float = 0.0:
	set(value):
		parry_chance_percent = value
		emit_changed()
@export_range(0.0, 100.0, 0.1, "suffix:%") var projectile_deflect_chance_percent: float = 0.0:
	set(value):
		projectile_deflect_chance_percent = value
		emit_changed()

@export_category("Reward")
## Gold paid to killer
@export_range(0, 1000, 1, "or_greater") var gold_reward: int = 5

@export_category("Loadout")
@export var weapons: Array[WeaponAsset] = []:
	set(value):
		weapons = value
		emit_changed()
@export var randomize_weapon: bool = false
