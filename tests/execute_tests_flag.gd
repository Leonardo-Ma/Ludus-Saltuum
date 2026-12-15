class_name ExecuteTestsFlag
extends Node

## Runs isolated startup tests alongside gameplay in debug editor runs

const MAX_FAILURE_OUTPUT_LENGTH: int = 2000
const PROCESS_POLL_INTERVAL_SECONDS: float = 0.1
const TEST_RUNNER: GDScript = preload("uid://cntfnfgw6oknr") # test_scene.gd

@export var run_tests_on_startup: bool = true

var _test_pid: int = -1

# fmt: off
func _ready() -> void:
	if not run_tests_on_startup or not OS.is_debug_build() or not OS.has_feature("editor"):
		return

	var test_directory: DirAccess = DirAccess.create_temp("ludus_tests")
	assert(test_directory != null, "Could not create test directory in " + name)
	var test_path: String = test_directory.get_current_dir()
	var log_path: String = test_path.path_join("godot.log")
	var arguments: PackedStringArray = [
		"--headless",
		"--fixed-fps", "60",
		"--path", ProjectSettings.globalize_path("res://"),
		"--log-file", log_path,
		"--script", "res://tests/startup_test_profile.gd",
		"--quit-after", "60000",
		"--", test_path,
	]
	print("Running isolated startup tests")
	var started_msec: int = Time.get_ticks_msec()
	var test_pid: int = OS.create_process(OS.get_executable_path(), arguments)
	assert(test_pid > 0, "Could not launch startup tests in " + name)
	_test_pid = test_pid
	while _test_pid == test_pid and OS.is_process_running(test_pid):
		await get_tree().create_timer(PROCESS_POLL_INTERVAL_SECONDS, true, false, true).timeout
	if _test_pid != test_pid:
		return

	var exit_code: int = OS.get_process_exit_code(test_pid)
	_test_pid = -1
	var report: String = FileAccess.get_file_as_string(log_path) if FileAccess.file_exists(log_path) else ""
	var passed_report: String = passed_summary(report)
	if exit_code == 0 and not passed_report.is_empty():
		print(passed_report)
		return

	var failure_report: String = failure_summary(report)
	if not failure_report.is_empty():
		push_error("Startup tests failed in %s\n%s" % [name, failure_report])
		return

	# Runner never reported: crash, --quit-after timeout or parse error before runner, where log tail is most relevant
	var elapsed_seconds: float = (Time.get_ticks_msec() - started_msec) / 1000.0
	push_error(
		"Startup tests did not complete successfully in %s (exit code %d after %.2f s)\n%s"
		% [name, exit_code, elapsed_seconds, report.right(MAX_FAILURE_OUTPUT_LENGTH)]
	)
# fmt: on


func _exit_tree() -> void:
	if _test_pid > 0 and OS.is_process_running(_test_pid):
		OS.kill(_test_pid)
	_test_pid = -1


#region Report parsing
## Returns runner pass line, empty when runner printed none
static func passed_summary(report: String) -> String:
	var lines: PackedStringArray = report.split("\n")
	var passed_line: int = _find_line(lines, TEST_RUNNER.PASSED_PREFIX)
	return "" if passed_line == -1 else lines[passed_line].strip_edges()


## Returns runner failure headline with its indented details, empty when runner printed none
static func failure_summary(report: String) -> String:
	var lines: PackedStringArray = report.split("\n")
	var failed_line: int = _find_line(lines, TEST_RUNNER.FAILED_PREFIX)
	if failed_line == -1:
		return ""

	var summary: PackedStringArray = [lines[failed_line]]
	for line: String in lines.slice(failed_line + 1):
		if not line.begins_with(TEST_RUNNER.DETAIL_INDENT):
			break
		summary.append(line)
	return "\n".join(summary)


## Returns index of first line starting with prefix, -1 when none does
static func _find_line(lines: PackedStringArray, prefix: String) -> int:
	for index: int in range(lines.size()):
		if lines[index].begins_with(prefix):
			return index
	return -1
#endregion
