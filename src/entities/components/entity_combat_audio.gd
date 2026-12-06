class_name EntityCombatAudio
extends Node

## Manage attack and damaged sound effects

const DAMAGED_SOUNDS: Array[AudioStream] = [
	preload("uid://c2uxva6p1yaxw"), # chequered_ink/punch.wav
	preload("uid://ygovytmkf0xu"), # chequered_ink/punch_2.wav
	preload("uid://c4qxkql51g7pm"), # chequered_ink/punch_3.wav
]

## When attacking, called by animation player
const ATTACK_SOUNDS: Array[AudioStream] = [
	preload("uid://domodec4epc7f"), # sword_slice.wav
	#preload("uid://doay56c5x3rwr"),  # sword_clash_2.wav
]

const BLOCK_SOUND: AudioStream = preload("uid://npmjgmdb3p1r") # wood_hit_01.ogg
const PERFECT_BLOCK_SOUND: AudioStream = preload("uid://doay56c5x3rwr") # sword_clash_2.wav

@onready var _entity: CharacterBody3D = owner as CharacterBody3D
@onready var _health: HealthComponent = %HealthComponent


func initialize() -> void:
	assert(_entity, "Entity owner missing in " + name)
	assert(_health, "Health missing in " + _entity.name)

	_health.hit_resolved.connect(_on_hit_resolved)


func _on_hit_resolved(result: HitResult) -> void:
	var sound: AudioStream
	match result.outcome:
		HitResult.Outcome.HIT:
			sound = DAMAGED_SOUNDS.pick_random()
		HitResult.Outcome.BLOCK:
			sound = BLOCK_SOUND
		HitResult.Outcome.PERFECT_BLOCK:
			sound = PERFECT_BLOCK_SOUND
	AudioManager.play_sound(sound, AudioManager.SoundBus.SFX, _entity.global_position)


func play_attack_sound() -> void:
	if ATTACK_SOUNDS.size() > 0:
		AudioManager.play_sound(ATTACK_SOUNDS.pick_random(), AudioManager.SoundBus.SFX, _entity.global_position)
