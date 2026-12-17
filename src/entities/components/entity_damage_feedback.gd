# TODO Find a better name and a better way to present regeneration and damage
class_name EntityDamageFeedback
extends Node

## Hit flash, heal pulse, size change blink and status cue flash through material overlay on all meshes of body

const DAMAGE_FLASH_COLOR: Color = Color(1.0, 1.0, 1.0, 0.5)
const DAMAGE_FLASH_DURATION: float = 0.2

const HEAL_FLASH_COLOR: Color = Color(0.3, 1.0, 0.3, 0.4)
const HEAL_FLASH_DURATION: float = 1.5

const SIZE_BLINK_COLOR: Color = Color(1.0, 0.9, 0.2, 0.3)
const SIZE_BLINK_HALF_PERIOD: float = 0.2
## Blinking continues this long after resize ends
const SIZE_BLINK_LINGER: float = 1.0

## Optional source of equipped mesh changes
@export var weapon_visual: WeaponVisual
@export var off_hand_visual: OffHandVisual
## Optional source of status cue flashes
@export var status_manager: StatusManager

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
	if status_manager:
		status_manager.status_added.connect(_on_status_added)


## Call after meshes were swapped so damage overlay covers new meshes
func refresh_meshes() -> void:
	assert(_material, "Damage material not initialized in " + name)

	for node: MeshInstance3D in _visual.find_children("*", "MeshInstance3D", true, false):
		node.material_overlay = _material


## Blinks during [param resize_duration] plus SIZE_BLINK_LINGER, each new resize restarts window
func play_size_change_blink(resize_duration: float) -> void:
	_kill_tween()
	_material.albedo_color = Color(SIZE_BLINK_COLOR, 0.0)
	# Whole blinks only, so loop always ends transparent
	var blink_count: int = ceili((resize_duration + SIZE_BLINK_LINGER) / (SIZE_BLINK_HALF_PERIOD * 2.0))
	_tween = create_tween().set_loops(blink_count)
	_tween.tween_property(_material, "albedo_color:a", SIZE_BLINK_COLOR.a, SIZE_BLINK_HALF_PERIOD).set_trans(Tween.TRANS_SINE)
	_tween.tween_property(_material, "albedo_color:a", 0.0, SIZE_BLINK_HALF_PERIOD).set_trans(Tween.TRANS_SINE)


func _on_hit_resolved(result: HitResult) -> void:
	if result.outcome != HitResult.Outcome.HIT:
		return
	if _health.current_health <= 0:
		_kill_tween()
		_material.albedo_color = DAMAGE_FLASH_COLOR
		return
	_play_flash(DAMAGE_FLASH_COLOR, DAMAGE_FLASH_DURATION, Tween.TRANS_CUBIC, Tween.EASE_OUT)


func _on_health_changed(new_health: int) -> void:
	if new_health > _prev_health:
		# Flash green on heal (pulse)
		_play_flash(HEAL_FLASH_COLOR, HEAL_FLASH_DURATION, Tween.TRANS_SINE, Tween.EASE_IN_OUT)

	_prev_health = new_health


func _on_status_added(active: ActiveStatusEffect) -> void:
	var cue: StatusCue = active.effect.cue
	if _health.current_health <= 0 or cue == null or cue.flash_color.a <= 0.0:
		return
	_play_flash(cue.flash_color, cue.flash_duration, Tween.TRANS_SINE, Tween.EASE_OUT)


## Shows [param color] at once, then fades it out over [param duration]
func _play_flash(color: Color, duration: float, transition: Tween.TransitionType, easing: Tween.EaseType) -> void:
	_kill_tween()
	_material.albedo_color = color
	_tween = create_tween()
	_tween.tween_property(_material, "albedo_color:a", 0.0, duration).set_trans(transition).set_ease(easing)


func _kill_tween() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
