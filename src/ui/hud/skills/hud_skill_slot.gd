class_name HUDSkillSlot
extends VBoxContainer

## View model for each skill UI, managed by skills view

const UNAVAILABLE_TINT: Color = Color(0.6, 0.6, 0.6, 0.8)
const COOLDOWN_TINT: Color = Color(0.4, 0.4, 0.4, 0.8)

var _tracked_skill: BaseSkill
var _connections: Array[SignalLink] = []
## Only tween allowed to drive slot modulate, replaced on every presentation change
var _modulate_tween: Tween
var _charge_tween: Tween
var _cooldown_tween: Tween
var _pulse_tween: Tween

@onready var skill_icon: TextureRect = %Skill
@onready var cooldown_progress: TextureProgressBar = %CooldownProgress
@onready var charge_label: Label = %ChargeLabel

@onready var skill_button_icon: PromptIcon = %SkillButtonIcon
@onready var skill_sufix_label: Label = %SkillSufixLabel

@onready var _active_outline: Panel = %ActiveOutline
@onready var _charge_meter: ProgressBar = %ChargeMeter


func setup(skill: BaseSkill) -> void:
	cleanup()
	_tracked_skill = skill
	show()
	skill_icon.texture = skill.definition.icon

	var skill_input_action: StringName = skill.definition.input_action
	skill_button_icon.action = skill_input_action
	skill_button_icon.refresh()
	skill_sufix_label.text = skill.definition.key_hint_suffix

	charge_label.hide()

	var mode: BaseSkill.HUDMode = skill.get_hud_mode()
	cooldown_progress.texture_progress = skill.definition.icon
	cooldown_progress.visible = mode == BaseSkill.HUDMode.COOLDOWN or mode == BaseSkill.HUDMode.COOLDOWN_SOFT
	cooldown_progress.value = 0.0

	_connect_skill_signals(skill, mode)
	_connect_and_track(skill.availability_changed, _update_availability_display)
	_update_availability_display(skill.is_available)


func _connect_skill_signals(skill: BaseSkill, mode: BaseSkill.HUDMode) -> void:
	match mode:
		BaseSkill.HUDMode.COOLDOWN:
			var cooldown: Cooldown = skill.get_cooldown()
			if cooldown == null:
				return
			_connect_and_track(cooldown.started, _start_cooldown)
			_connect_and_track(cooldown.finished, _finish_cooldown)
			# Binding mid-cooldown resumes its progress
			if not cooldown.is_ready():
				_drain_cooldown(cooldown.get_remaining(), cooldown.get_duration())
				_set_modulate(COOLDOWN_TINT)

		BaseSkill.HUDMode.COOLDOWN_SOFT:
			_connect_and_track(skill.cooldown_soft_started, _start_cooldown_unblocked)

		BaseSkill.HUDMode.CHARGES:
			_connect_and_track(skill.charges_updated, _update_charge_display)
			_connect_and_track(skill.cooldown_soft_started, _start_cooldown_unblocked)

		BaseSkill.HUDMode.TOGGLE, BaseSkill.HUDMode.TOGGLE_METER:
			_connect_and_track(skill.toggled, _update_toggle_display)
			_update_toggle_display(skill.is_toggled_on())
			if mode == BaseSkill.HUDMode.TOGGLE_METER:
				_connect_and_track(skill.charge_rate_changed, _animate_charge)
				_animate_charge(skill.get_charge_rate())
				_charge_meter.show()

		BaseSkill.HUDMode.NONE:
			pass


func _connect_and_track(sig: Signal, callable: Callable) -> void:
	sig.connect(callable)
	_connections.append(SignalLink.new(sig, callable))


func cleanup() -> void:
	for link: SignalLink in _connections:
		# Freed skill already dropped its connections, and querying its Signal would log an error
		if link.source.get_object() != null and link.source.is_connected(link.target):
			link.source.disconnect(link.target)
	_connections.clear()

	_tracked_skill = null

	_kill_pulse_tween()

	_set_modulate(Color.WHITE)
	scale = Vector2.ONE
	_stop_cooldown_tween()
	cooldown_progress.value = 0.0
	_stop_charge_tween()
	_charge_meter.hide()
	_active_outline.hide()
	_update_availability_display(true)

	hide()


func _update_toggle_display(active: bool) -> void:
	_active_outline.visible = active


#region Charge meter
func _animate_charge(rate: float) -> void:
	_stop_charge_tween()
	var charge_ratio: float = _tracked_skill.get_charge_ratio()
	_charge_meter.value = charge_ratio
	if rate == 0.0:
		return

	var target: float = 1.0 if rate > 0.0 else 0.0
	var duration: float = (target - charge_ratio) / rate
	_charge_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_STOP).set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_charge_tween.tween_property(_charge_meter, "value", target, duration)


func _stop_charge_tween() -> void:
	if _charge_tween:
		_charge_tween.kill()
		_charge_tween = null
#endregion


#region Skills slots animations

func _update_availability_display(available: bool) -> void:
	var tint: Color = Color.WHITE if available else UNAVAILABLE_TINT
	skill_icon.self_modulate = tint
	skill_button_icon.modulate = tint


#region Modulation
## Static tint, cancels running feedback so it cannot overwrite current state
func _set_modulate(tint: Color) -> void:
	_kill_modulate_tween()
	modulate = tint


## Replaces running feedback, latest presentation state wins
func _restart_modulate_tween() -> Tween:
	_kill_modulate_tween()
	_modulate_tween = create_tween()
	return _modulate_tween


func _kill_modulate_tween() -> void:
	if _modulate_tween:
		_modulate_tween.kill()
		_modulate_tween = null
#endregion


#region Cooldowns
func _start_cooldown(duration: float) -> void:
	_drain_cooldown(duration, duration)
	_set_modulate(COOLDOWN_TINT)
	_show_input_blocked_feedback()


func _start_cooldown_unblocked(duration: float) -> void:
	_drain_cooldown(duration, duration)


## Starts from remaining share of [param duration], restarting replaces running drain
func _drain_cooldown(remaining: float, duration: float) -> void:
	_stop_cooldown_tween()
	cooldown_progress.value = 100.0 * remaining / duration if duration > 0.0 else 0.0
	# Pauses and steps with physics like GameplayClock, which cooldowns read
	_cooldown_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_STOP).set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_cooldown_tween.tween_property(cooldown_progress, "value", 0.0, remaining)


func _stop_cooldown_tween() -> void:
	if _cooldown_tween:
		_cooldown_tween.kill()
		_cooldown_tween = null


func _finish_cooldown() -> void:
	_stop_cooldown_tween()
	cooldown_progress.value = 0.0
	if is_instance_valid(_tracked_skill) and not _tracked_skill.is_available:
		_set_modulate(Color.WHITE)
		return

	_set_modulate(Color(2.0, 2.0, 2.0, 1.0))
	var mod_tween: Tween = _restart_modulate_tween()
	mod_tween.tween_property(self, "modulate", Color.WHITE, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_play_pulse_animation()

#endregion


func _update_charge_display(charges: int) -> void:
	charge_label.text = str(charges)
	charge_label.visible = charges > 0
	if charges == 0:
		_set_modulate(Color(0.3, 0.3, 0.3, 0.6))
	else:
		_set_modulate(Color(1.0, 1.0, 1.0, 1.0))


func _play_pulse_animation() -> void:
	_kill_pulse_tween()
	# Own handle, killed pulses never emit finished so only handle can release them
	_pulse_tween = create_tween()
	_pulse_tween.tween_property(self, "scale", Vector2(1.15, 1.15), 0.08)
	_pulse_tween.tween_property(self, "scale", Vector2(1.0, 1.0), 0.08)


func _kill_pulse_tween() -> void:
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_pulse_tween = null


func _show_input_blocked_feedback() -> void:
	var original_modulate: Color = modulate
	var tween: Tween = _restart_modulate_tween()
	modulate = Color(1.0, 0.3, 0.3, 1.0)
	tween.tween_interval(0.1)
	tween.tween_callback(
		func() -> void:
			modulate = original_modulate,
	)
#endregion


## Tracked skill signal connection, released on cleanup
class SignalLink:
	var source: Signal
	var target: Callable


	func _init(link_source: Signal, link_target: Callable) -> void:
		source = link_source
		target = link_target
