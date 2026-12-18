extends Node

## Pools one-shot effects per scene, so repeated impacts reuse instances instead of instantiating each time [br]
## Cosmetic and local only, multiplayer replicates gameplay events and each peer plays its own effects

## Playback observability, like AudioManager.sound_played
signal effect_played(effect: OneShotVFX, scene: PackedScene)

## Simultaneous instances per effect scene, extra requests are dropped
const MAX_ACTIVE_PER_EFFECT: int = 16

var _pools: Dictionary[PackedScene, EffectPool]


func _ready() -> void:
	# Effects freeze with gameplay, unlike always-processing AudioManager
	process_mode = Node.PROCESS_MODE_PAUSABLE
	# Effects never cross run boundaries, loading save mid-run starts gameplay without passing main menu
	ApplicationStateManager.main_menu_opened.connect(clear)
	ApplicationStateManager.gameplay_started.connect(clear)


## Plays [param scene], whose root must be OneShotVFX, at [param effect_transform]
func play_effect(scene: PackedScene, effect_transform: Transform3D) -> void:
	assert(scene != null, "VFXManager received null effect scene in " + name)
	if not _pools.has(scene):
		_pools[scene] = EffectPool.new()
	var pool: EffectPool = _pools[scene]

	var effect: OneShotVFX
	if not pool.idle.is_empty():
		effect = pool.idle.pop_back()
	elif pool.active.size() >= MAX_ACTIVE_PER_EFFECT:
		return
	else:
		effect = scene.instantiate()
		add_child(effect)
		effect.finished.connect(_on_effect_finished.bind(pool, effect))

	pool.active.append(effect)
	effect.global_transform = effect_transform
	effect.show()
	effect.play()
	effect_played.emit(effect, scene)


## Frees every pooled instance, active ones included
func clear() -> void:
	for pool: EffectPool in _pools.values():
		for effect: OneShotVFX in pool.active + pool.idle:
			effect.queue_free()
	_pools.clear()


func _on_effect_finished(pool: EffectPool, effect: OneShotVFX) -> void:
	pool.active.erase(effect)
	effect.hide()
	pool.idle.append(effect)


class EffectPool:
	extends RefCounted

	var active: Array[OneShotVFX]
	var idle: Array[OneShotVFX]
