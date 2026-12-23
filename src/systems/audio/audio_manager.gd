extends Node

## Positional playback observability, AI hearing uses PerceptionEvents.noise_emitted instead
signal sound_played(sound: AudioStream, bus: SoundBus, sound_position: Vector3)

enum SoundBus {
	UNASSIGNED = 0,
	MASTER = 1,
	MUSIC = 2,
	SFX = 3,
	UI = 4,
}

const BUS_NAMES: Dictionary[SoundBus, String] = { SoundBus.MASTER: "Master", SoundBus.MUSIC: "Music", SoundBus.SFX: "SFX", SoundBus.UI: "UI" }

const MIN_VOLUME_DB: float = -80.0
const _MAX_VOLUME_BOOST_DB: float = 6.0
const _MASTER_LIMITER_EFFECT_INDEX: int = 0

## Simultaneous plays per positional sound, extra requests are dropped
const MAX_ACTIVE_PER_SOUND: int = 16

var _base_volume_db: Dictionary[SoundBus, float] = { }
var _positional_pools: Dictionary[AudioStream, PositionalPool] = { }
## Pausable parent of positional players, so they halt with gameplay while UI sounds keep playing
var _positional_players: Node = Node.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_positional_players.name = "PositionalPlayers"
	_positional_players.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_positional_players)
	# Halted sounds never cross run boundaries, loading save mid-run starts gameplay without passing main menu
	ApplicationStateManager.main_menu_opened.connect(clear_positional_sounds)
	ApplicationStateManager.gameplay_started.connect(clear_positional_sounds)


#region Public API

## Plays world sound that halts while game is paused
func play_sound(sound: AudioStream, bus: SoundBus, position: Vector3) -> void:
	assert(sound != null, "AudioManager received null sound in " + name)
	if not _positional_pools.has(sound):
		_positional_pools[sound] = PositionalPool.new()
	var pool: PositionalPool = _positional_pools[sound]

	var player: AudioStreamPlayer3D
	if not pool.idle.is_empty():
		player = pool.idle.pop_back()
	elif pool.active.size() >= MAX_ACTIVE_PER_SOUND:
		return
	else:
		player = AudioStreamPlayer3D.new()
		player.stream = sound
		_positional_players.add_child(player)
		player.finished.connect(_on_positional_finished.bind(pool, player))

	pool.active.append(player)
	player.bus = BUS_NAMES[bus]
	player.global_position = position
	player.play()

	sound_played.emit(sound, bus, position)


## Frees every pooled positional player, active ones included
func clear_positional_sounds() -> void:
	for pool: PositionalPool in _positional_pools.values():
		for player: AudioStreamPlayer3D in pool.active + pool.idle:
			player.queue_free()
	_positional_pools.clear()


func play_ui_sound(sound: AudioStream) -> void:
	assert(sound != null, "AudioManager received null UI sound in " + name)

	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = sound
	player.bus = BUS_NAMES[SoundBus.UI]
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()


## Persistence in SettingsManager, this only drives AudioServer
func set_bus_volume(bus: SoundBus, volume_db: float) -> void:
	var bus_name: String = BUS_NAMES[bus]
	var bus_index: int = AudioServer.get_bus_index(bus_name)
	assert(bus_index >= 0, "Audio bus missing in " + name + ": " + bus_name)

	AudioServer.set_bus_volume_db(bus_index, volume_db)


func get_bus_volume(bus: SoundBus) -> float:
	var bus_name: String = BUS_NAMES[bus]
	var bus_index: int = AudioServer.get_bus_index(bus_name)
	assert(bus_index >= 0, "Audio bus missing in " + name + ": " + bus_name)

	return AudioServer.get_bus_volume_db(bus_index)


## Slider 0..1 with squared attenuation below midpoint and up to +6 dB above bus layout volume
func set_bus_volume_from_slider(bus: SoundBus, slider_value: float) -> void:
	assert(slider_value >= 0.0 and slider_value <= 1.0, "Invalid volume slider value in " + name)

	var bus_name: String = BUS_NAMES[bus]
	var bus_index: int = AudioServer.get_bus_index(bus_name)
	assert(bus_index >= 0, "Audio bus missing in " + name + ": " + bus_name)

	if not _base_volume_db.has(bus):
		_base_volume_db[bus] = AudioServer.get_bus_volume_db(bus_index)

	var gain_db: float = _get_slider_gain_db(slider_value)
	if bus == SoundBus.MASTER:
		# Godot applies bus volume after effects, so boost before the limiter
		var effect: AudioEffect = AudioServer.get_bus_effect(bus_index, _MASTER_LIMITER_EFFECT_INDEX)
		assert(effect is AudioEffectHardLimiter, "Master limiter missing in " + name)
		var limiter: AudioEffectHardLimiter = effect
		limiter.pre_gain_db = maxf(gain_db, 0.0)
		gain_db = minf(gain_db, 0.0)

	var volume_db: float = -INF if slider_value == 0.0 else maxf(_base_volume_db[bus] + gain_db, MIN_VOLUME_DB)
	AudioServer.set_bus_volume_db(bus_index, volume_db)


func mute_all() -> void:
	var bus_index: int = AudioServer.get_bus_index(BUS_NAMES[SoundBus.MASTER])
	assert(bus_index >= 0, "Audio bus missing in " + name + ": " + BUS_NAMES[SoundBus.MASTER])

	AudioServer.set_bus_mute(bus_index, true)


func unmute_all() -> void:
	var bus_index: int = AudioServer.get_bus_index(BUS_NAMES[SoundBus.MASTER])
	assert(bus_index >= 0, "Audio bus missing in " + name + ": " + BUS_NAMES[SoundBus.MASTER])

	AudioServer.set_bus_mute(bus_index, false)

#endregion


func _on_positional_finished(pool: PositionalPool, player: AudioStreamPlayer3D) -> void:
	pool.active.erase(player)
	pool.idle.append(player)


#region Slider Gain

func _get_slider_gain_db(slider_value: float) -> float:
	if slider_value <= AudioSettings.DEFAULT_VOLUME:
		var relative_volume: float = slider_value / AudioSettings.DEFAULT_VOLUME
		return linear_to_db(relative_volume * relative_volume)

	var boost_ratio: float = inverse_lerp(AudioSettings.DEFAULT_VOLUME, 1.0, slider_value)
	return lerpf(0.0, _MAX_VOLUME_BOOST_DB, boost_ratio)

#endregion


class PositionalPool:
	extends RefCounted

	var active: Array[AudioStreamPlayer3D]
	var idle: Array[AudioStreamPlayer3D]
