class_name GameplayPlayground
extends Node3D

## Rebuilds the local gameplay scene between isolated fixtures and normal playthroughs

const ROUTE_SEED: int = 4802
const PROCEDURAL_ROUTE: int = -1
const FIXTURE_SAVE_BLOCK: StringName = &"playground_fixture"

static var _next_scenario: int = PROCEDURAL_ROUTE
static var _show_selector_on_start: bool = true

## Scenario order matches the selector's buttons
@export var fixtures: Array[PackedScene]

var _switching: bool = false
var _active_scenario: int = PROCEDURAL_ROUTE

@onready var _fixture_mount: Node3D = %Fixtures
@onready var _selector: PlaygroundSelector = %Selector
@onready var _player: PlayerEntity = %Player


#region Startup
func _ready() -> void:
	var profile: String = ProjectSettings.get_setting("testing/playground_profile", "")
	var data_root: String = OS.get_environment("LUDUS_TEST_DATA_DIR")
	if (
		profile.is_empty() or data_root.is_empty() or not OS.get_user_data_dir().begins_with(data_root + "/")
		or SteamWorks.steam_enabled or SaveManager.has_cloud_backend() or not Talo.settings.offline_mode
	):
		push_error("Open %s with the playground launch in docs/architecture/unit_test.md" % name)
		get_tree().quit(1)
		return

	get_window().title = "Ludus Saltuum Playground — " + profile
	_active_scenario = _next_scenario
	_selector.scenario_requested.connect(select_scenario)
	_selector.reset_requested.connect(reset_scenario)
	_start_scenario.call_deferred()


func _start_scenario() -> void:
	if _active_scenario == PROCEDURAL_ROUTE:
		ChunkManager.stage_new_game_seed(ROUTE_SEED)
		SaveManager.reset_finished.connect(_on_new_route)
	else:
		var fixture: PlaygroundFixture = fixtures[_active_scenario].instantiate()
		_fixture_mount.add_child(fixture)
		fixture.prepare_player(_player)
		SaveManager.request_save_block(FIXTURE_SAVE_BLOCK)
		ApplicationStateManager.main_menu_requested.connect(_on_fixture_main_menu)
		ApplicationStateManager.request_play_from_save()

	_selector.present(_show_selector_on_start)


func _on_new_route() -> void:
	_player.global_transform = CheckpointManager.get_default_spawn_transform()
	ChunkManager.stage_new_game_seed(ROUTE_SEED)
#endregion


#region Scenario lifecycle
## Switches to a fixture or to the production main menu for procedural play
func select_scenario(index: int) -> void:
	if not _switching:
		assert(index >= PROCEDURAL_ROUTE and index < fixtures.size(), "Unknown fixture in " + name)
		_switching = true
		_reload_scenario.call_deferred(index)


func reset_scenario() -> void:
	select_scenario(_active_scenario)


func _on_fixture_main_menu() -> void:
	select_scenario(PROCEDURAL_ROUTE)


func _reload_scenario(index: int) -> void:
	if _active_scenario == PROCEDURAL_ROUTE:
		SaveManager.save_for_quit()
	if not ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.MAIN_MENU):
		ApplicationStateManager.request_main_menu()
	CheckpointManager.reset_checkpoint()
	ChunkManager.clear_level()
	_next_scenario = index
	_show_selector_on_start = false
	var error: Error = get_tree().reload_current_scene()
	if error != OK:
		push_error("Could not reload %s (%d)" % [name, error])
		get_tree().quit(1)


func _exit_tree() -> void:
	SaveManager.release_save_block(FIXTURE_SAVE_BLOCK)
#endregion
