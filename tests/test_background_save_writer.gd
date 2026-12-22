extends ProjectTest

## Verifies BackgroundSaveWriter runs encode and persist off main thread and completes each write exactly once

signal _write_completed


func run_tests() -> void:
	await _test_joined_write()
	await _test_deferred_write()
	await _test_failed_write()
	await _test_shutdown_skips_completion()
	print("BackgroundSaveWriter test completed.")


func _test_joined_write() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-writer-joined")
	assert(directory != null, "Could not isolate joined write fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var writer: BackgroundSaveWriter = BackgroundSaveWriter.new()
	var data: SaveData = SaveFixtures.autosave(40, 1, 7)
	var image: Image = Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	image.fill(Color.CORNFLOWER_BLUE)
	var preview: PackedByteArray = image.save_webp_to_buffer()
	var encode_threads: Array[int] = []
	var encode: Callable = func() -> PackedByteArray:
		encode_threads.append(OS.get_thread_caller_id())
		return preview
	var completions: Array[bool] = []
	var busy_during_completion: Array[bool] = []
	var completed_data: Array[SaveData] = []
	var completed: Callable = func(written: SaveData, persisted: bool) -> void:
		completions.append(persisted)
		busy_during_completion.append(writer.is_busy())
		completed_data.append(written)

	writer.wait()
	assert(completions.is_empty() and not writer.is_busy(), "Idle wait ran a completion in " + name)
	writer.start(store, data, encode, completed)
	assert(writer.is_busy(), "Writer was idle while write was pending in " + name)
	writer.wait()
	assert(completions == [true], "Joined write did not complete once as persisted in " + name)
	assert(busy_during_completion == [false], "Writer stayed busy during its completion in " + name)
	assert(completed_data[0] == data, "Completion received another snapshot in " + name)
	assert(encode_threads.size() == 1 and encode_threads[0] != OS.get_main_thread_id(), "Thumbnail was not encoded on worker in " + name)
	assert(store.read_slot(data.get_slot_index()).data.thumbnail_webp == preview, "Encoded thumbnail was not persisted in " + name)

	await get_tree().process_frame
	await get_tree().process_frame
	assert(completions.size() == 1, "Deferred worker callback completed a joined write again in " + name)


func _test_deferred_write() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-writer-deferred")
	assert(directory != null, "Could not isolate deferred write fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var writer: BackgroundSaveWriter = BackgroundSaveWriter.new()
	var data: SaveData = SaveFixtures.autosave(40, 2, 9)
	var completion_threads: Array[int] = []
	var completed: Callable = func(_written: SaveData, persisted: bool) -> void:
		completion_threads.append(OS.get_thread_caller_id())
		assert(persisted, "Deferred write was not persisted in " + name)
		_write_completed.emit()

	writer.start(store, data, Callable(), completed)
	await _write_completed
	assert(completion_threads == [OS.get_main_thread_id()], "Deferred completion did not run once on main thread in " + name)
	assert(not writer.is_busy(), "Writer stayed busy after deferred completion in " + name)
	assert(store.read_slot(data.get_slot_index()).data.player.gold == 9, "Deferred write did not persist snapshot in " + name)


func _test_failed_write() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-writer-failed")
	assert(directory != null, "Could not isolate failed write fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var writer: BackgroundSaveWriter = BackgroundSaveWriter.new()
	var data: SaveData = SaveFixtures.autosave(40, 3)
	data.auto_save_number = 0
	var completions: Array[bool] = []
	var completed: Callable = func(_written: SaveData, persisted: bool) -> void:
		completions.append(persisted)

	writer.start(store, data, Callable(), completed)
	writer.wait()
	assert(completions == [false], "Rejected write was reported as persisted in " + name)
	assert(store.read_slot(data.get_slot_index()) == null, "Rejected write reached disk in " + name)
	await get_tree().process_frame
	await get_tree().process_frame
	assert(completions.size() == 1, "Rejected write completed twice in " + name)


func _test_shutdown_skips_completion() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-writer-shutdown")
	assert(directory != null, "Could not isolate shutdown write fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var writer: BackgroundSaveWriter = BackgroundSaveWriter.new()
	var data: SaveData = SaveFixtures.autosave(40, 4, 11)
	var completions: Array[bool] = []
	var completed: Callable = func(_written: SaveData, persisted: bool) -> void:
		completions.append(persisted)

	writer.start(store, data, Callable(), completed)
	writer.shutdown()
	assert(not writer.is_busy(), "Shutdown left writer busy in " + name)
	assert(store.read_slot(data.get_slot_index()).data.player.gold == 11, "Shutdown did not let in-flight write finish in " + name)
	await get_tree().process_frame
	await get_tree().process_frame
	assert(completions.is_empty(), "Shutdown still published the write in " + name)
