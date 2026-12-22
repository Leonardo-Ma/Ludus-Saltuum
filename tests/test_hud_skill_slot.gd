extends ProjectTest

## Verifies skill slot tint follows latest cooldown state when cooldown restarts or resets during feedback animations

const HUD_SKILL_SLOT: PackedScene = preload("uid://dih45d4ygmyww") # skill.tscn
const FIREBALL: SkillDefinition = preload("uid://bqq32jxlbtgpc") # fireball.tres
const COOLDOWN_SECONDS: float = 1.0
## Outlasts blocked input flash and finish flash, shorter than COOLDOWN_SECONDS
const FEEDBACK_SETTLE_SECONDS: float = 0.5

var _skill: CooldownSkill
var _slot: HUDSkillSlot


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	_skill = CooldownSkill.new()
	_skill.definition = FIREBALL
	add_child(_skill)
	_slot = HUD_SKILL_SLOT.instantiate()
	add_child(_slot)
	_slot.setup(_skill)

	await _test_restart_during_finish_flash()
	await _test_reset_during_blocked_flash()

	_slot.free()
	_skill.free()
	get_tree().paused = was_paused
	print("HUD skill slot test completed.")


func _test_restart_during_finish_flash() -> void:
	var cooldown: Cooldown = _skill.get_cooldown()
	cooldown.start(COOLDOWN_SECONDS)
	cooldown.reset()
	cooldown.start(COOLDOWN_SECONDS)
	await get_tree().create_timer(FEEDBACK_SETTLE_SECONDS).timeout
	assert(_slot.modulate == HUDSkillSlot.COOLDOWN_TINT, "Finish flash overwrote restarted cooldown tint in " + name)
	cooldown.reset()
	await get_tree().create_timer(FEEDBACK_SETTLE_SECONDS).timeout


## Unavailable skill finishes without flash, so only stale blocked feedback could leave cooldown tint behind
func _test_reset_during_blocked_flash() -> void:
	var cooldown: Cooldown = _skill.get_cooldown()
	cooldown.start(COOLDOWN_SECONDS)
	_skill.is_available = false
	cooldown.reset()
	await get_tree().create_timer(FEEDBACK_SETTLE_SECONDS).timeout
	assert(_slot.modulate == Color.WHITE, "Blocked feedback restored cooldown tint after reset in " + name)
	_skill.is_available = true


## Minimal cooldown-gated skill, slot reads only its definition and cooldown
class CooldownSkill extends BaseSkill:
	@onready var _cooldown: Cooldown = Cooldown.new(&"TestCooldown")


	func _ready() -> void:
		add_child(_cooldown, false, Node.INTERNAL_MODE_BACK)


	func get_hud_mode() -> HUDMode:
		return HUDMode.COOLDOWN


	func get_cooldown() -> Cooldown:
		return _cooldown
