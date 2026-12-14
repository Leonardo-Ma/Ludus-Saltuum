# TODO Find a better name and a better way to present regeneration and damage
class_name EntityDamageFeedback
extends Node

## Hit flash and heal pulse through material overlay on all meshes of body

const DAMAGE_FLASH_COLOR: Color = Color(1.0, 1.0, 1.0, 0.5)
const DAMAGE_FLASH_DURATION: float = 0.2
const HEAL_FLASH_COLOR: Color = Color(0.3, 1.0, 0.3, 0.4)
const HEAL_FLASH_DURATION: float = 1.5

## Optional source of equipped mesh changes
@export var weapon_visual: WeaponVisual
@export var off_hand_visual: OffHandVisual

@onready var _entity: CharacterBody3D = owner
@onready var _visual: Node3D = %Visual
@onready var _health: HealthComponent = %HealthComponent
@onready var _hurtbox: Hurtbox = %Hurtbox

var _material: StandardMaterial3D
var _tween: Tween
var _prev_health: int = 0


func initialize() -> void:
	assert(_entity, "Entity owner missing for " + name)
	assert(_visual, "Visual missing for " + _entity.name)
	assert(_health, "HealthComponent missing for " + _entity.name)

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.albedo_color = Color(1.0, 1.0, 1.0, 0.0)

	refresh_meshes()

	if _visual is CharacterVisual:
		var character_visual: CharacterVisual = _visual
		character_visual.meshes_replaced.connect(refresh_meshes)
	if weapon_visual:
		weapon_visual.weapon_replaced.connect(refresh_meshes)
	if off_hand_visual:
		off_hand_visual.equipment_replaced.connect(refresh_meshes)

	_prev_health = _health.current_health
	_health.died.connect(_kill_tween)
	_hurtbox.hit_resolved.connect(_on_hit_resolved)
	_health.health_changed.connect(_on_health_changed)


## Call after meshes were swapped so damage overlay covers new meshes
func refresh_meshes() -> void:
	assert(_material, "Damage material not initialized in " + name)

	for node: MeshInstance3D in _visual.find_children("*", "MeshInstance3D", true, false):
		node.material_overlay = _material


func _on_hit_resolved(result: HitResult) -> void:
	if result.outcome != HitResult.Outcome.HIT:
		return
	_kill_tween()
	_material.albedo_color = DAMAGE_FLASH_COLOR
	if _health.current_health <= 0:
		return
	_tween = create_tween()
	_tween.tween_property(_material, "albedo_color:a", 0.0, DAMAGE_FLASH_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _on_health_changed(new_health: int) -> void:
	if new_health > _prev_health:
		_kill_tween()
		# Flash green on heal (pulse)
		_material.albedo_color = HEAL_FLASH_COLOR
		_tween = create_tween()
		_tween.tween_property(_material, "albedo_color:a", 0.0, HEAL_FLASH_DURATION).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	_prev_health = new_health


func _kill_tween() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
