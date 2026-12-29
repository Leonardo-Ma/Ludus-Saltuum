# TODO Rename file to ui_view
class_name UIView
extends CanvasLayer

## View controller UI scene root. Implements View of MVC
## Registers itself to UIManager
## Child order defines layering back to front (Gameplay, Menus, Transitions, Popups, Notifications, Diagnostics, TextKeyboard)
## z_index stays 0 so drawing and input picking agree
## Only GrayscaleOverlay leaves that order: own CanvasLayer (layer 100) tints every tier above

const MENU_SCROLL_MAX_SPEED: float = 1000.0
const MENU_SCROLL_EXPONENT: float = 2.0

var _player: PlayerEntity

@onready var _menus: MenusView = %Menus
@onready var _hud: HUDView = %HUD
@onready var _overlays: OverlaysView = %Overlays
@onready var _environment_fade: EnvironmentFadeOverlay = %EnvironmentFade
@onready var _demo_end_transition: DemoEndTransitionPresenter = %DemoEndTransitionPresenter
@onready var _popups: PopupsManager = %Popups
@onready var _debug: DebugView = %DebugInterface
@onready var _text_keyboard: TextKeyboard = %TextKeyboard


func _ready() -> void:
	UIManager.register_ui(self)

	present(ApplicationStateManager.get_current_state())
	_demo_end_transition.covered.connect(_show_state.bind(ApplicationStateManager.GameState.DEMO_END))
	SettingsManager.hud_settings_changed.connect(_refresh_hud_visibility)
	PossessionManager.controlled_entity_changed.connect(_on_controlled_entity_changed)
	_on_controlled_entity_changed(PossessionManager.controlled_entity)


#region Menu input
func _process(delta: float) -> void:
	if has_open_popup() or is_text_keyboard_open():
		return

	var axis: float = Input.get_axis(InputActions.MENU_SCROLL_UP, InputActions.MENU_SCROLL_DOWN)
	if axis != 0.0:
		var response: float = signf(axis) * pow(absf(axis), MENU_SCROLL_EXPONENT)
		_menus.scroll_vertical_by(response * MENU_SCROLL_MAX_SPEED * delta)
#endregion


#region Presentation
## Menus show screen registered for state, HUD / overlays / popups only while playing
## Open popups are closed by PopupsManager on state change
## Demo ending keeps last gameplay view until its transition covers it
func present(state: ApplicationStateManager.GameState) -> void:
	if state != ApplicationStateManager.GameState.DEMO_END:
		_show_state(state)


func _show_state(state: ApplicationStateManager.GameState) -> void:
	var is_playing: bool = state == ApplicationStateManager.GameState.PLAYING
	_menus.show_screen(state)
	set_process(_menus.visible)
	_hud.visible = is_playing and SettingsManager.settings.hud.hud_visible
	_overlays.visible = is_playing
	_popups.visible = is_playing


func has_open_popup() -> bool:
	return _popups.has_open_popup()


func close_open_popup() -> void:
	_popups.close_open_popup()


func request_confirmation(kind: ConfirmationPopup.Kind) -> bool:
	return await _popups.request_confirmation(kind)


func request_icon_confirmation(icons: Array[CompressedTexture2D]) -> bool:
	return await _popups.request_icon_confirmation(icons)


func open_save_name_editor(current_name: String, submit: Callable, show_keyboard: bool = false) -> void:
	_popups.open_save_name_editor(current_name, submit, show_keyboard)


func open_text_keyboard(field: Control, placement_anchor: Control) -> bool:
	return _text_keyboard.open_for(field, placement_anchor)


func is_text_keyboard_open() -> bool:
	return _text_keyboard.is_open()


func _refresh_hud_visibility() -> void:
	_hud.visible = SettingsManager.settings.hud.hud_visible and ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING)
#endregion


#region Player binding
func _on_controlled_entity_changed(entity: Node3D) -> void:
	var checkpoint_input: CheckpointReturnInput = entity.get_node(^"%CheckpointReturnInput") if entity != null else null
	_hud.bind_checkpoint_return(checkpoint_input)
	var player: PlayerEntity = PossessionManager.get_controlled_player()
	if player != _player:
		bind_player(player)


## Assigns this view's gameplay data source after its children are ready
func bind_player(player: PlayerEntity) -> void:
	if is_instance_valid(_player):
		if _player.ready.is_connected(_bind_player_features):
			_player.ready.disconnect(_bind_player_features)
		if _player.tree_exiting.is_connected(_on_player_exiting):
			_player.tree_exiting.disconnect(_on_player_exiting)
	_player = player
	if _player == null:
		_clear_player_features()
		return
	_player.tree_exiting.connect(_on_player_exiting, CONNECT_ONE_SHOT)
	if _player.is_node_ready():
		_bind_player_features()
	else:
		_clear_player_features()
		_player.ready.connect(_bind_player_features, CONNECT_ONE_SHOT)


func _on_player_exiting() -> void:
	bind_player(null)


func _clear_player_features() -> void:
	_hud.bind_player_features(null, null, null, null)
	_overlays.bind_player_features(null, null)
	_environment_fade.bind_transition(null)
	_menus.bind_player_features(null, null, null)
	if is_instance_valid(_debug):
		_debug.bind_player(null, null)


func _bind_player_features() -> void:
	var economy: EconomyController = _player.get_node(^"%EconomyController")
	var skills: SkillsController = _player.get_node(^"%SkillsController")
	var cosmetics: CosmeticsController = _player.get_node(^"%CosmeticsController")
	var transition: EnvironmentTransitionController = _player.get_node(^"%EnvironmentTransitionController")
	_hud.bind_player_features(economy, skills, _player.health, _player.status_manager)
	_overlays.bind_player_features(_player.health, cosmetics)
	_environment_fade.bind_transition(transition)
	_menus.bind_player_features(economy, cosmetics, skills)
	if is_instance_valid(_debug):
		var movement: PlayerMovementComponent = _player.movement
		_debug.bind_player(_player, movement)
#endregion
