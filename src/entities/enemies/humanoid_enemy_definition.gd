@tool
class_name HumanoidEnemyDefinition
extends EnemyDefinition

## Shared configuration for a humanoid enemy variant: character, loadout and guard odds

@export var character: CharacterEntityAsset:
	set(value):
		character = value
		emit_changed()
@export var animation_profile: AnimationProfile

@export_category("Ranged")
## Optional projectile configuration for ranged attacks
@export var projectile_attack: ProjectileAttack

@export_category("Guard")
## Full horizontal arc
@export_range(0.0, 360.0, 0.1, "suffix:°") var guard_arc_degrees: float = 120.0
## Applies only while holding a shield, parry and deflect need none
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

@export_category("Loadout")
@export var weapons: Array[WeaponAsset] = []:
	set(value):
		weapons = value
		emit_changed()
@export var randomize_weapon: bool = false
## Random one is held in off hand, two-handed weapons leave no room for it
@export var shields: Array[OffHandEquipment] = []:
	set(value):
		shields = value
		emit_changed()
## Chance to spawn holding one of shields
@export_range(0.0, 100.0, 0.1, "suffix:%") var shield_chance_percent: float = 0.0:
	set(value):
		shield_chance_percent = value
		emit_changed()
