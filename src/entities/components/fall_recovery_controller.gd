class_name FallRecoveryController
extends Node

## Recovers owning body once it falls fall_margin below its respawn point [br]
## Fall damage applies first, lethal falls leave recovery to death sequence

const FALL_RECOVERY_DELAY: float = 2.0

## Optional, needs health
@export var fall_attack: Attack
@export var health: HealthComponent
## Distance below respawn point where fall recovery starts
@export var fall_margin: float = 30.0

@onready var _body: Node3D = owner
@onready var _respawn_controller: RespawnController = %RespawnController


func _ready() -> void:
	assert((fall_attack == null) == (health == null), "Fall damage needs both attack and health in " + name)


# Polled, small or fast bodies can pass through an overlap shape in one physics step
func _physics_process(_delta: float) -> void:
	if not _respawn_controller.can_recover():
		return
	if _body.global_position.y > _respawn_controller.get_respawn_transform().origin.y - fall_margin:
		return
	if health != null:
		health.take_damage(fall_attack)
		if health.current_health <= 0:
			return
	_respawn_controller.recover_from_fall(FALL_RECOVERY_DELAY)
