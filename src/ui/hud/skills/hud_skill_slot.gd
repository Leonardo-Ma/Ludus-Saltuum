class_name HUDSkillSlot
extends VBoxContainer

## View model for each skill UI, managed by skills view

const UNAVAILABLE_TINT: Color = Color(0.6, 0.6, 0.6, 0.8)

var _tracked_skill: BaseSkill
var _connections: Array[Dictionary] = []
var _tweens: Array[Tween] = []
var _charge_tween: Tween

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
			_connect_and_track(skill.cooldown_started, _start_cooldown)
			_connect_and_track(skill.cooldown_finished, _finish_cooldown)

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


func _get_action_key(action_name: String, fallback: String) -> String:
	if InputMap.has_action(action_name):
		var events: Array[InputEvent] = InputMap.action_get_events(action_name)
		for event: InputEvent in events:
			if event is InputEventKey:
				return OS.get_keycode_string(event.physical_keycode)
			if event is InputEventMouseButton:
				return "M" + str(event.button_index)
	return fallback


func _connect_and_track(sig: Signal, callable: Callable) -> void:
	sig.connect(callable)
	_connections.append({ "signal": sig, "callable": callable })


func cleanup() -> void:
	for conn: Dictionary in _connections:
		if conn.signal.is_connected(conn.callable):
			conn.signal.disconnect(conn.callable)
	_connections.clear()

	_tracked_skill = null

	for t: Tween in _tweens:
		if is_instance_valid(t):
			t.kill()
	_tweens.clear()

	if has_meta("pulse_tween"):
		var old_tween: Tween = get_meta("pulse_tween")
		if is_instance_valid(old_tween):
			old_tween.kill()
		remove_meta("pulse_tween")

	modulate = Color.WHITE
	scale = Vector2.ONE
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


#region Cooldowns
func _create_tracked_tween() -> Tween:
	var t: Tween = create_tween()
	_tweens.append(t)
	t.finished.connect(
		func() -> void:
			_tweens.erase(t),
	)
	return t


func _start_cooldown(duration: float) -> void:
	var tween: Tween = _create_tracked_tween()
	cooldown_progress.value = 100.0
	tween.tween_property(cooldown_progress, "value", 0.0, duration)
	modulate = Color(0.4, 0.4, 0.4, 0.8)
	_show_input_blocked_feedback()


func _start_cooldown_unblocked(duration: float) -> void:
	var tween: Tween = _create_tracked_tween()
	cooldown_progress.value = 100.0
	tween.tween_property(cooldown_progress, "value", 0.0, duration)


func _finish_cooldown() -> void:
	cooldown_progress.value = 0.0
	if is_instance_valid(_tracked_skill) and not _tracked_skill.is_available:
		modulate = Color.WHITE
		return

	modulate = Color(2.0, 2.0, 2.0, 1.0)
	var mod_tween: Tween = _create_tracked_tween()
	mod_tween.tween_property(self, "modulate", Color.WHITE, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_play_pulse_animation()

#endregion


func _update_charge_display(charges: int) -> void:
	charge_label.text = str(charges)
	charge_label.visible = charges > 0
	if charges == 0:
		modulate = Color(0.3, 0.3, 0.3, 0.6)
	else:
		modulate = Color(1.0, 1.0, 1.0, 1.0)


func _play_pulse_animation() -> void:
	if has_meta("pulse_tween"):
		var old_tween: Tween = get_meta("pulse_tween")
		if is_instance_valid(old_tween):
			old_tween.kill()

	var tween: Tween = _create_tracked_tween()
	tween.tween_property(self, "scale", Vector2(1.15, 1.15), 0.08)
	tween.tween_property(self, "scale", Vector2(1.0, 1.0), 0.08)
	set_meta("pulse_tween", tween)


func _show_input_blocked_feedback() -> void:
	var original_modulate: Color = modulate
	var tween: Tween = _create_tracked_tween()
	modulate = Color(1.0, 0.3, 0.3, 1.0)
	tween.tween_interval(0.1)
	tween.tween_callback(
		func() -> void:
			modulate = original_modulate,
	)
#endregion
