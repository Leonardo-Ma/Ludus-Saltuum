extends ProjectTest

## Verifies late HUD binding and switching between two live players

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const SKILL_CATALOGUE: SkillCatalogue = preload("uid://6ygr0ieawafb") # skill_catalogue.tres
const FEATHER_FALL: SkillDefinition = preload("uid://dcw2dwhnvq7ri") # feather_fall.tres
const SPEED_BUFF: StatusEffect = preload("uid://62y38laatth2") # speed_up.tres
const MAGE_CHARACTER: CharacterEntityAsset = preload("uid://cq06jgmjen48") # mage.tres
const MAGE_COSMETIC_ID: StringName = &"character.mage"


func run_tests() -> void:
	await get_tree().process_frame

	var first: PlayerEntity = PLAYER_SCENE.instantiate()
	var second: PlayerEntity = PLAYER_SCENE.instantiate()
	var first_economy: EconomyController = first.get_node(^"%EconomyController")
	var second_economy: EconomyController = second.get_node(^"%EconomyController")
	var first_skills: SkillsController = first.get_node(^"%SkillsController")
	var second_skills: SkillsController = second.get_node(^"%SkillsController")
	var first_input: InputController = first.get_node(^"%InputController")
	var skill: SkillDefinition = SKILL_CATALOGUE.definitions[0]
	first_skills.startup_skills = [skill, FEATHER_FALL]
	PlayerEvents.player_finished_spawning.connect(
		func(spawned: PlayerEntity) -> void:
			assert(spawned == first and first_skills.get_skill(skill) != null, "Spawn completed before startup skills in " + name)
			assert(not first_input.is_processing_input(), "Player input active during menu spawn in " + name),
		CONNECT_ONE_SHOT,
	)
	add_child(first)
	add_child(second)
	var feather_fall: BaseSkill = first_skills.get_skill(FEATHER_FALL)
	_toggle_skill(feather_fall)
	assert(feather_fall.is_toggled_on(), "Feather Fall input did not activate skill in " + name)

	first_economy.add_score(25)
	first_economy.add_gold(4)
	second_economy.add_score(50)
	second_economy.add_gold(8)

	var extending_buff: StatusEffect = SPEED_BUFF.duplicate()
	extending_buff.stack_mode = StatusEffect.StackMode.ADD_DURATION
	var pickup: StatusCollectible = StatusCollectible.new()
	pickup.status_effect = extending_buff
	pickup.apply_effect(first)
	var active_buff: ActiveStatusEffect = first.status_manager.get_active_statuses()[0]
	# Simulates 2 seconds already elapsed
	active_buff.start_time -= 2.0
	active_buff.end_time -= 2.0

	PossessionManager.set_controlled_player(first)
	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	var hud: HUDView = ui.get_node(^"%HUD")
	var score_view: ScoreView = hud.get_node(^"%Score")
	var gold_view: GoldView = hud.get_node(^"%Gold")
	var score: Label = score_view.get_node(^"%ScoreCounter")
	var gold: Label = gold_view.get_node(^"%GoldCounter")
	var buff_slot: PowerUpSlot = hud.power_ups.power_ups_container.get_child(0)
	var buff_progress: TextureProgressBar = buff_slot.get_node(^"%CooldownProgress")
	var skill_slots: HBoxContainer = hud.skills_panel.get_node(^"%SkillsContainer")
	var feather_fall_slot: HUDSkillSlot = skill_slots.get_child(SKILL_CATALOGUE.get_order(FEATHER_FALL))
	var feather_fall_outline: Panel = feather_fall_slot.get_node(^"%ActiveOutline")
	var settings_menu: SettingsMenuView = ui.get_node(^"%Menus/%SettingsMenu")
	var key_bindings_panel: KeyBindingsPanel = settings_menu.get_node(^"%KeyBindingsPanel")
	var feather_fall_row: RebindingRow = key_bindings_panel._rows[FEATHER_FALL.input_action]
	assert(feather_fall_row.visible, "Key bindings missed assigned player's unlocked skill in " + name)

	assert(score.text == "25" and gold.text == "4" and hud.skills_panel.visible, "Late HUD missed assigned player's initial state in " + name)
	assert(feather_fall_outline.visible, "Late HUD missed active Feather Fall in " + name)
	_toggle_skill(feather_fall)
	assert(not feather_fall_outline.visible, "Disabled Feather Fall kept its outline in " + name)
	_toggle_skill(feather_fall)
	assert(feather_fall_outline.visible, "Reactivated Feather Fall lost its outline in " + name)
	assert(buff_slot.visible and buff_progress.texture_progress == SPEED_BUFF.hud_icon, "Late HUD missed active buff in " + name)
	assert(is_equal_approx(buff_progress.value, 20.0), "Late HUD missed elapsed buff time in " + name)
	pickup.apply_effect(first)
	assert(is_equal_approx(buff_progress.value, 10.0), "HUD missed extended buff timer in " + name)

	PossessionManager.set_controlled_player(null)
	assert(score.text == "0" and gold.text == "0" and not hud.skills_panel.visible, "HUD retained state after control was cleared in " + name)
	assert(not feather_fall_outline.visible, "Unbound HUD kept Feather Fall outline in " + name)
	assert(not feather_fall_row.visible, "Key bindings kept skill of unbound player in " + name)
	PossessionManager.set_controlled_player(first)
	assert(score.text == "25" and gold.text == "4" and hud.skills_panel.visible, "HUD missed reassigned player's state in " + name)
	assert(feather_fall_outline.visible, "Rebound HUD missed active Feather Fall in " + name)

	PossessionManager.set_controlled_player(second)
	assert(
		is_equal_approx(Achievements.get_progress_ratio(AchievementDefinition.Id.SCORE_100), 0.5),
		"Achievements missed selected player's score in " + name,
	)
	first_economy.add_score(10)
	first_economy.add_gold(10)
	first_skills.unlock(skill)
	first.health.current_health -= 1
	pickup.apply_effect(first)
	assert(score.text == "50" and gold.text == "8", "Old player's economy updated rebound HUD in " + name)
	assert(not hud.skills_panel.visible, "Old player's skills updated rebound HUD in " + name)
	assert(hud.player_healthbar.value == second.health.current_health, "Old player's health updated rebound HUD in " + name)
	assert(not buff_slot.visible, "Old player's buff updated rebound HUD in " + name)

	second_economy.add_score(20)
	second_economy.add_gold(8)
	second_skills.unlock(skill)
	second.health.current_health -= 1
	assert(score.text == "70" and gold.text == "16", "New player's economy did not update HUD in " + name)
	assert(
		is_equal_approx(Achievements.get_progress_ratio(AchievementDefinition.Id.SCORE_100), 0.7),
		"Selected player's points did not update achievements in " + name,
	)
	assert(hud.skills_panel.visible, "New player's skills did not update HUD in " + name)
	assert(hud.player_healthbar.value == second.health.current_health, "New player's health did not update HUD in " + name)
	var second_spec: StatusSpec = StatusSpec.new(SPEED_BUFF)
	second_spec.override_duration(5.0)
	second.status_manager.apply_status(second_spec)
	assert(buff_slot.visible and is_zero_approx(buff_progress.value), "Direct status application did not update HUD in " + name)
	var second_buff: ActiveStatusEffect = second.status_manager.get_active_statuses()[0]
	second.status_manager.update_timers(second_buff.end_time)
	assert(not buff_slot.visible, "Expired buff stayed visible in " + name)

	_test_cosmetics(ui, second_economy)
	second.free()
	assert(score.text == "0" and gold.text == "0", "Unbound HUD retained player state in " + name)
	assert(PossessionManager.controlled_entity == null, "Freed player remained assigned as controlled entity in " + name)
	ui.free()


## Called directly, input of player spawned behind menu is disabled
func _toggle_skill(skill: BaseSkill) -> void:
	skill.on_input_pressed()


func _test_cosmetics(ui: UIView, economy: EconomyController) -> void:
	var menus: MenusView = ui.get_node(^"%Menus")
	var cosmetics_menu: CosmeticsMenuView = menus.get_node(^"%CosmeticsMenu")
	var weapon_cards: CosmeticSlotTab = cosmetics_menu.get_node(^"%WeaponsTab")
	var gold_view: GoldView = cosmetics_menu.get_node(^"%Gold")
	var card: CosmeticCard = weapon_cards.get_child(2)
	var button: BuyCosmeticButton = card.get_node(^"%BuyCosmetic")
	var gold_label: Label = gold_view.get_node(^"%GoldCounter")
	var gold_icon: TextureRect = gold_view.get_node(^"%GoldIcon")
	var price: int = card.asset.price
	assert(button.disabled, "Unaffordable cosmetic was enabled in " + name)
	assert(button.icon == gold_icon.texture and button.text == str(price), "Purchase button lost gold icon or price in " + name)
	economy.add_gold(price)
	assert(not button.disabled and gold_label.text == str(economy.gold), "Cosmetics menu missed gold update in " + name)
	button.pressed.emit()
	assert(button.disabled and button.icon == button.equipped_texture, "Purchase did not equip cosmetic in " + name)
	assert(gold_label.text == "16", "Purchase did not refresh balance in " + name)
	var cosmetics: CosmeticsController = economy.get_node(^"%CosmeticsController")
	cosmetics.reset()
	assert(
		button.icon == gold_icon.texture and button.icon_alignment == HORIZONTAL_ALIGNMENT_LEFT,
		"Reset lost purchase icon or alignment in " + name,
	)
	var controlled_player: PlayerEntity = PossessionManager.get_controlled_player()
	PossessionManager.set_controlled_player(null)
	assert(button.disabled and button.text == str(price), "Unbound cosmetic did not show a disabled price in " + name)
	assert(not button.has_theme_color_override(&"font_disabled_color"), "Unbound cosmetic retained affordability color in " + name)
	PossessionManager.set_controlled_player(controlled_player)
	_test_off_hand_shop(cosmetics_menu, economy, cosmetics)
	_test_demo_lock(weapon_cards, cosmetics)
	_test_character_shop(cosmetics_menu, controlled_player)


func _test_demo_lock(cards: CosmeticSlotTab, cosmetics: CosmeticsController) -> void:
	cosmetics._is_demo = true
	cosmetics.owned_changed.emit()
	var locked_count: int = 0
	for card: CosmeticCard in cards.get_children():
		var button: BuyCosmeticButton = card.get_node(^"%BuyCosmetic")
		var preview: SubViewportContainer = card.get_node(^"%SubViewportContainer")
		var is_locked: bool = cosmetics.is_blocked(card.asset)
		var is_dark: bool = preview.modulate == card.locked_preview_tint
		locked_count += int(is_locked)
		assert(is_dark == is_locked, "Preview of %s did not match demo lock in %s" % [card.asset.cosmetic_id, name])
		assert((button.icon == button.blocked_texture) == is_locked, "Button of %s did not match demo lock in %s" % [card.asset.cosmetic_id, name])
	assert(locked_count > 0, "Demo locked no weapon in " + name)

	cosmetics._is_demo = false
	cosmetics.owned_changed.emit()
	for card: CosmeticCard in cards.get_children():
		var preview: SubViewportContainer = card.get_node(^"%SubViewportContainer")
		assert(preview.modulate == Color.WHITE, "Unlocked %s stayed dark in %s" % [card.asset.cosmetic_id, name])


func _test_off_hand_shop(menu: CosmeticsMenuView, economy: EconomyController, cosmetics: CosmeticsController) -> void:
	var off_hand_cards: CosmeticSlotTab = menu.get_node(^"%OffHandTab")
	var empty_card: CosmeticCard = off_hand_cards.get_child(0)
	var shield_card: CosmeticCard = off_hand_cards.get_child(1)
	var shield_button: BuyCosmeticButton = shield_card.get_node(^"%BuyCosmetic")
	var empty_button: BuyCosmeticButton = empty_card.get_node(^"%BuyCosmetic")
	var guard_stats: Control = shield_card.get_node(^"%GuardStats")
	var empty_icon: TextureRect = empty_card.get_node(^"%EmptyIcon")
	assert(guard_stats.visible and empty_icon.visible, "Off-hand cards missed their shield stats or empty icon in " + name)
	assert(shield_button.disabled and empty_button.disabled, "Shop enabled unaffordable or equipped gear in " + name)
	var gold_before_purchase: int = economy.gold
	economy.add_gold(shield_card.asset.price)
	shield_button.pressed.emit()
	assert(economy.gold == gold_before_purchase, "Off-hand shop charged the wrong amount in " + name)
	assert(cosmetics.get_equipped_id(CosmeticAsset.Slot.OFF_HAND) == shield_card.asset.cosmetic_id, "Off-hand card did not equip purchase in " + name)
	empty_button.pressed.emit()
	assert(cosmetics.get_equipped_id(CosmeticAsset.Slot.OFF_HAND) == empty_card.asset.cosmetic_id, "Shield stayed equipped in " + name)


func _test_character_shop(menu: CosmeticsMenuView, player: PlayerEntity) -> void:
	var costumes: CosmeticSlotTab = menu.get_node(^"%CostumesTab")
	var mage_card: CosmeticCard
	for card: CosmeticCard in costumes.get_children():
		if card.asset.cosmetic_id == MAGE_COSMETIC_ID:
			mage_card = card
			break
	assert(mage_card != null, "Mage cosmetic card missing in " + name)

	var mage_model: Node3D = MAGE_CHARACTER.character_mesh.instantiate()
	var mage_skeleton: Skeleton3D = mage_model.get_node(^"Rig_Medium/Skeleton3D")
	var mage_meshes: Array[Mesh] = _get_body_meshes(mage_skeleton)
	mage_model.free()

	var viewport: SubViewportContainer = mage_card.get_node(^"%SubViewportContainer")
	var preview_meshes: Array[Mesh] = []
	for instance: MeshInstance3D in viewport.find_children("*", "MeshInstance3D", true, false):
		preview_meshes.append(instance.mesh)
	for mesh: Mesh in mage_meshes:
		assert(preview_meshes.has(mesh), "Mage card preview missing body mesh in " + name)

	var visual: CharacterVisual = player.get_node(^"%Visual")
	var skeleton: Skeleton3D = visual.get_node(^"%Skeleton3D")
	var knight_meshes: Array[Mesh] = _get_body_meshes(skeleton)
	assert(not mage_meshes.is_empty() and mage_meshes != knight_meshes, "Character test meshes are indistinguishable in " + name)

	var save_controller: PlayerSaveController = player.get_node(^"%PlayerSaveController")
	save_controller.economy_controller.add_gold(mage_card.asset.price)
	var buy_button: BuyCosmeticButton = mage_card.get_node(^"%BuyCosmetic")
	buy_button.pressed.emit()
	assert(_get_body_meshes(skeleton) == mage_meshes, "Buying Mage did not replace Knight meshes in " + name)

	var saved: PlayerSaveData = PlayerSaveData.new()
	save_controller.build_save_data(saved)
	assert(saved.equipped_ids.has(MAGE_COSMETIC_ID), "Save missed equipped Mage in " + name)
	assert(save_controller.cosmetics_controller.equip(&"character.knight"), "Could not re-equip Knight in " + name)
	assert(_get_body_meshes(skeleton) == knight_meshes, "Re-equipping Knight did not restore its meshes in " + name)
	save_controller.apply_save_data(saved)
	assert(_get_body_meshes(skeleton) == mage_meshes, "Applying save did not restore Mage meshes in " + name)


func _get_body_meshes(skeleton: Skeleton3D) -> Array[Mesh]:
	var meshes: Array[Mesh] = []
	for child: Node in skeleton.get_children():
		if child is MeshInstance3D:
			meshes.append(child.mesh)
	return meshes
