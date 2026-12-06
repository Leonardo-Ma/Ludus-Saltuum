# TODO Also queue_free upon hitting generic world collision
class_name Projectile
extends Area3D

## Moves in a straight line and expires on contact or when its lifetime ends

@export var sound_effect: AudioStreamOggVorbis

var _velocity: Vector3 = Vector3.ZERO
var _time_left: float = 0.0

@onready var _hitbox: Hitbox = %Hitbox


func _ready() -> void:
	assert(_hitbox, "Hitbox missing in " + name)
	assert(collision_layer == 0 and collision_mask == 9, name + " must have no layer and mask world and world objects")

	set_physics_process(false)
	body_entered.connect(_on_body_entered)
	_hitbox.hit_landed.connect(_on_hit_landed)


## Call after add_child and positioning, faces -Z along travel
func launch(projectile_attack: ProjectileAttack, new_shooter: AggressiveEntity, direction: Vector3) -> void:
	_velocity = direction * projectile_attack.projectile_speed
	_time_left = projectile_attack.projectile_lifetime
	_hitbox.source_override = new_shooter
	_hitbox.attack = projectile_attack.with_delivery(HitDelivery.Approach.ALONG_TRAVEL, null, direction)
	new_shooter.tree_exiting.connect(_on_shooter_exiting, CONNECT_ONE_SHOT)
	scale = new_shooter.global_basis.get_scale()

	if not direction.is_zero_approx():
		look_at(global_position + direction)

	set_physics_process(true)

	AudioManager.play_sound(sound_effect, AudioManager.SoundBus.SFX, global_position)


func _physics_process(delta: float) -> void:
	assert(_hitbox.attack, "Projectile moved before launch in " + name)
	global_position += _velocity * delta
	_time_left -= delta
	if _time_left <= 0.0:
		queue_free()


# NOTE World contact may arrive before damage contact in the same physics step
func _on_body_entered(body: Node3D) -> void:
	if body is AggressiveEntity and body.hurtbox.monitoring:
		return
	queue_free()


func _on_shooter_exiting() -> void:
	_hitbox.source_override = null


func _on_hit_landed(_hurtbox: Hurtbox) -> void:
	set_physics_process(false)
	_hitbox.attack = null
	queue_free()
