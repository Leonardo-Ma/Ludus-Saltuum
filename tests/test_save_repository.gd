extends ProjectTest

## Verifies SaveRepository indexing, queries, retirement, recovery and ID allocation on isolated storage


func run_tests() -> void:
	_test_indexing_and_queries()
	_test_pending_reads()
	_test_retirement()
	_test_recover_slots()
	_test_drop_missing_slots()
	_test_recovery_candidates()
	_test_playthrough_id_allocation()
	print("SaveRepository test completed.")


func _test_indexing_and_queries() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-repository-index")
	assert(directory != null, "Could not isolate repository index fixture in " + name)
	var repository: SaveRepository = SaveRepository.new(directory.get_current_dir())
	var base: int = SaveFixtures.revision_base()
	var first: SaveData = SaveFixtures.autosave(40, 1, 1, base)
	var second: SaveData = SaveFixtures.autosave(40, 2, 2, base + 1_000)
	second.display_name = "Run"
	second.display_name_modified_at_usec = 5
	var other: SaveData = SaveFixtures.autosave(48, 1, 3, base + 2_000)
	for data: SaveData in [first, second, other]:
		assert(repository.store.persist(data.get_slot_index(), data), "Could not seed repository index fixture in " + name)
	repository.index_snapshot(first)
	repository.index_slot(second.get_slot_index(), true)
	repository.index_snapshot(other)

	assert(repository.has_any_save(), "Indexed repository reported no saves in " + name)
	assert(repository.get_latest_slot() == other.get_slot_index(), "Latest slot ignored newest playthrough in " + name)
	assert(repository.get_latest_slot(40) == second.get_slot_index(), "Latest slot ignored playthrough filter in " + name)
	assert(repository.get_latest_entry(40).gold == 2, "Latest entry did not match latest slot in " + name)
	var rows: Array[SaveCatalog.SaveEntry] = repository.get_browse_entries()
	assert(rows.size() == 2 and rows[0].playthrough_id == 48, "Browser rows were not one newest entry per playthrough in " + name)
	assert(repository.get_autosaves(40).size() == 2, "Autosave history missed an indexed slot in " + name)
	assert(repository.get_playthrough_entries(40)[0].slot_index == second.get_slot_index(), "Playthrough entries were not newest first in " + name)
	assert(repository.get_playthrough_display_name(40) == "Run", "Display name was not read from catalog in " + name)
	assert(repository.get_name_entry(40).slot_index == second.get_slot_index(), "Name entry pointed at unnamed snapshot in " + name)
	assert(repository.get_playthrough_display_name(48).is_empty(), "Unnamed playthrough reported a name in " + name)
	assert(repository.get_slot_data(first.get_slot_index(), true).player.gold == 1, "Slot data did not read committed snapshot in " + name)
	assert(repository.get_slot_data(-5, true) == null, "Invalid slot ID returned data in " + name)

	var always: Callable = func(_slot_index: int) -> bool:
		return true
	assert(repository.next_auto_number(40, always) == 3, "Rotation skipped first empty timed slot in " + name)
	var third_slot: int = SaveCatalog.auto_slot_id(40, 3)
	var skip_third: Callable = func(slot_index: int) -> bool:
		return slot_index != third_slot
	assert(repository.next_auto_number(40, skip_third) == 4, "Rotation used unwritable timed slot in " + name)

	var first_path: String = repository.store.slot_path(first.get_slot_index())
	var original: String = FileAccess.get_file_as_string(first_path)
	var future: Dictionary = JSON.parse_string(original)
	future[SaveSnapshotCodec.TEXT_VERSION_KEY] = SaveSchemaMigration.CURRENT_VERSION + 1
	assert(FileAccess.open(first_path, FileAccess.WRITE).store_string(JSON.stringify(future)), "Could not stage future snapshot in " + name)
	repository.index_slot(first.get_slot_index(), true)
	assert(repository.get_autosaves(40).size() == 1, "Future snapshot stayed listed in " + name)
	assert(FileAccess.open(first_path, FileAccess.WRITE).store_string(original), "Could not restore original snapshot in " + name)
	repository.index_slot(first.get_slot_index(), true)
	assert(repository.get_autosaves(40).size() == 2, "Reindex did not restore committed snapshot in " + name)

	assert(DirAccess.remove_absolute(repository.store.slot_path(other.get_slot_index())) == OK, "Could not remove index fixture in " + name)
	repository.index_slot(other.get_slot_index(), true)
	assert(repository.get_latest_slot(48) == -1, "Reindex kept missing snapshot listed in " + name)


func _test_pending_reads() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-repository-pending")
	assert(directory != null, "Could not isolate repository pending fixture in " + name)
	var repository: SaveRepository = SaveRepository.new(directory.get_current_dir())
	var base: int = SaveFixtures.revision_base()
	var committed: SaveData = SaveFixtures.autosave(40, 1, 1, base)
	assert(repository.store.persist(committed.get_slot_index(), committed), "Could not seed committed pending fixture in " + name)
	var interrupted: SaveData = SaveFixtures.autosave(40, 1, 2, base + 1_000_000)
	var tmp: String = repository.store.tmp_path(committed.get_slot_index())
	assert(SaveSnapshotCodec.write(tmp, interrupted) == OK, "Could not stage interrupted write in " + name)
	var primary_path: String = repository.store.slot_path(committed.get_slot_index())
	for path: String in [primary_path, tmp]:
		var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		document["player"]["obsolete_test"] = true
		assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not stage pending read diagnostic in " + name)

	var report: SaveReadResult = repository.get_slot_report(committed.get_slot_index(), true)
	assert(report.data.player.gold == 2, "Idle read ignored interrupted write in " + name)
	assert(
		report.issues == ["%s - [player] Unknown saved field 'obsolete_test', preserved" % tmp],
		"Unselected primary diagnostics leaked in " + name,
	)
	report = repository.get_slot_report(committed.get_slot_index(), false)
	assert(report.data.player.gold == 1, "Busy read used in-flight file in " + name)
	assert(
		report.issues == ["%s - [player] Unknown saved field 'obsolete_test', preserved" % primary_path],
		"Busy read included pending diagnostics in " + name,
	)
	repository.index_slot(committed.get_slot_index(), false)
	assert(repository.get_latest_entry(40).gold == 1, "Busy reindex used in-flight file in " + name)
	repository.index_slot(committed.get_slot_index(), true)
	assert(repository.get_latest_entry(40).gold == 2, "Idle reindex ignored interrupted write in " + name)


func _test_retirement() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-repository-retirement")
	assert(directory != null, "Could not isolate repository retirement fixture in " + name)
	var repository: SaveRepository = SaveRepository.new(directory.get_current_dir())
	var retired: SaveData = SaveFixtures.autosave(40, 1)
	var kept: SaveData = SaveFixtures.autosave(48, 1)
	for data: SaveData in [retired, kept]:
		assert(repository.store.persist(data.get_slot_index(), data), "Could not seed repository retirement fixture in " + name)
		repository.index_snapshot(data)
	var orphaned_paths: Array[String] = [
		repository.store.backup_path(42),
		repository.store.backup_path(43) + ".old",
		repository.store.tmp_path(44),
		repository.store._install_path(45),
	]
	for path: String in orphaned_paths:
		assert(FileAccess.open(path, FileAccess.WRITE).store_string("interrupted"), "Could not seed orphaned retirement fixture in " + name)

	assert(repository.store.remember_retirement(40), "Could not commit retirement fixture in " + name)
	var retired_ids: Array[int] = [40]
	repository.retire(retired_ids)
	assert(repository.get_latest_slot(40) == -1, "Retired playthrough stayed listed in " + name)
	assert(not FileAccess.file_exists(repository.store.slot_path(retired.get_slot_index())), "Retirement left snapshot on disk in " + name)
	for path: String in orphaned_paths:
		assert(not FileAccess.file_exists(path), "Retirement left orphaned snapshot %s in %s" % [path, name])
	assert(repository.get_slot_data(retired.get_slot_index(), true) == null, "Retired slot still returned data in " + name)
	assert(repository.get_latest_slot(48) == kept.get_slot_index(), "Retirement removed another playthrough in " + name)

	repository.unlist_playthrough(48)
	assert(repository.get_latest_slot(48) == -1, "Unlisted playthrough stayed in browser in " + name)
	assert(repository.get_slot_data(kept.get_slot_index(), true) != null, "Unlisting removed files in " + name)


func _test_recover_slots() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-repository-recovery")
	assert(directory != null, "Could not isolate repository recovery fixture in " + name)
	var repository: SaveRepository = SaveRepository.new(directory.get_current_dir())
	var base: int = SaveFixtures.revision_base()
	var committed: SaveData = SaveFixtures.autosave(56, 1, 1, base)
	var slot_index: int = committed.get_slot_index()
	assert(repository.store.persist(slot_index, committed), "Could not seed repository recovery fixture in " + name)
	var tmp: String = repository.store.tmp_path(slot_index)
	assert(SaveSnapshotCodec.write(tmp, SaveFixtures.autosave(56, 1, 2, base + 1_000_000)) == OK, "Could not stage interrupted write in " + name)
	var remote_only: int = SaveCatalog.auto_slot_id(64, 1)
	var extra_slots: Array[int] = [remote_only, slot_index]

	var recovered: Array[int] = repository.recover_slots(extra_slots, true)
	assert(recovered.has(slot_index) and recovered.has(remote_only), "Recovery skipped local or remote slot in " + name)
	assert(recovered.count(slot_index) == 1, "Recovery visited a slot twice in " + name)
	assert(not FileAccess.file_exists(tmp), "Recovery left interrupted write in " + name)
	assert(repository.get_slot_data(slot_index, false).player.gold == 2, "Recovery did not promote newer write in " + name)
	assert(repository.get_latest_entry(56).gold == 2, "Recovery did not index promoted snapshot in " + name)


func _test_drop_missing_slots() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-repository-missing")
	assert(directory != null, "Could not isolate repository missing fixture in " + name)
	var repository: SaveRepository = SaveRepository.new(directory.get_current_dir())
	var base: int = SaveFixtures.revision_base()
	var removed: SaveData = SaveFixtures.autosave(40, 1, 1, base)
	var backed_up: SaveData = SaveFixtures.autosave(48, 1, 2, base)
	for data: SaveData in [removed, backed_up]:
		assert(repository.store.persist(data.get_slot_index(), data), "Could not seed repository missing fixture in " + name)
		repository.index_snapshot(data)
	assert(repository.drop_missing_slots().is_empty(), "Saves present on disk were dropped in " + name)

	var backed_up_path: String = repository.store.slot_path(backed_up.get_slot_index())
	assert(
		DirAccess.rename_absolute(backed_up_path, repository.store.backup_path(backed_up.get_slot_index())) == OK,
		"Could not stage backup in " + name,
	)
	assert(DirAccess.remove_absolute(repository.store.slot_path(removed.get_slot_index())) == OK, "Could not remove snapshot in " + name)
	assert(repository.drop_missing_slots() == [removed.get_slot_index()], "Removed snapshot was not the only dropped slot in " + name)
	assert(repository.get_latest_slot(40) == -1, "Removed snapshot stayed listed in " + name)
	assert(repository.get_latest_slot(48) == backed_up.get_slot_index(), "Slot with remaining backup was dropped in " + name)


func _test_recovery_candidates() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-repository-candidates")
	assert(directory != null, "Could not isolate repository candidate fixture in " + name)
	var repository: SaveRepository = SaveRepository.new(directory.get_current_dir())
	var base: int = SaveFixtures.revision_base()
	var older: SaveData = SaveFixtures.autosave(40, SaveCatalog.RECOVERY_NUMBER, 1, base)
	var slot_index: int = older.get_slot_index()
	assert(repository.store.persist(slot_index, older), "Could not seed backup candidate in " + name)
	var newer: SaveData = SaveFixtures.autosave(40, SaveCatalog.RECOVERY_NUMBER, 2, base + 1_000_000)
	assert(repository.store.persist(slot_index, newer), "Could not seed primary candidate in " + name)
	var primary_path: String = repository.store.slot_path(slot_index)
	var backup_path: String = repository.store.backup_path(slot_index)
	for path: String in [primary_path, backup_path]:
		var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		document["player"]["obsolete_test"] = true
		assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not stage candidate diagnostic in " + name)

	var seen: Array[int] = []
	var reject_all: Callable = func(data: SaveData) -> bool:
		seen.append(data.player.gold)
		return false
	assert(repository.try_recovery_candidates(slot_index, 40, reject_all).data == null, "Rejected candidates reported success in " + name)
	assert(seen == [2, 1], "Candidates were not offered primary first, then backup in " + name)

	seen.clear()
	var accept_backup: Callable = func(data: SaveData) -> bool:
		seen.append(data.player.gold)
		return data.player.gold == 1
	var report: SaveReadResult = repository.try_recovery_candidates(slot_index, 40, accept_backup)
	assert(report.data != null, "Backup candidate was not applied in " + name)
	assert(seen == [2, 1], "Backup was not offered after rejected primary in " + name)
	assert(report.issues.has("%s - Gameplay validation rejected snapshot" % primary_path), "Rejected primary diagnostic was lost in " + name)
	assert(report.issues.has("%s - [player] Unknown saved field 'obsolete_test', preserved" % backup_path), "Backup diagnostic was lost in " + name)

	seen.clear()
	var accept_first: Callable = func(data: SaveData) -> bool:
		seen.append(data.player.gold)
		return true
	report = repository.try_recovery_candidates(slot_index, 40, accept_first)
	assert(report.data != null, "Primary candidate was not applied in " + name)
	assert(seen == [2], "Candidate scan continued after successful apply in " + name)
	assert(
		report.issues == ["%s - [player] Unknown saved field 'obsolete_test', preserved" % primary_path],
		"Selected primary diagnostics changed in " + name,
	)

	assert(FileAccess.open(primary_path, FileAccess.WRITE).store_string("broken snapshot"), "Could not stage corrupt primary in " + name)
	report = repository.try_recovery_candidates(slot_index, 40, accept_backup)
	assert(report.data != null and report.path == backup_path, "Corrupt primary blocked backup in " + name)
	assert(report.issues.has("%s - Invalid JSON document, snapshot rejected" % primary_path), "Corrupt primary diagnostic was lost in " + name)

	seen.clear()
	report = repository.try_recovery_candidates(slot_index, 48, accept_first)
	assert(report.data == null, "Another playthrough's snapshot was applied in " + name)
	assert(
		not report.issues.has("%s - Gameplay validation rejected snapshot" % backup_path),
		"Foreign playthrough reported gameplay rejection in " + name,
	)
	assert(seen.is_empty(), "Another playthrough's snapshot was offered in " + name)


func _test_playthrough_id_allocation() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-repository-allocation")
	assert(directory != null, "Could not isolate repository allocation fixture in " + name)
	var repository: SaveRepository = SaveRepository.new(directory.get_current_dir())
	var remote_free: Callable = func(_playthrough_id: int) -> bool:
		return false
	var allocated: int = repository.allocate_playthrough_id(remote_free)
	assert(SaveCatalog.is_playthrough_id(allocated), "Allocated ID is not a playthrough ID in " + name)
	assert(allocated >= SaveCatalog.FIRST_PLAYTHROUGH_ID, "Allocated ID was below the first playthrough ID in " + name)

	var offered: Array[int] = []
	var first_taken: Callable = func(playthrough_id: int) -> bool:
		offered.append(playthrough_id)
		return offered.size() == 1
	var retried: int = repository.allocate_playthrough_id(first_taken)
	assert(offered.size() == 2 and retried == offered[1], "Allocation did not retry after remote collision in " + name)
	assert(retried != offered[0], "Allocation returned remotely taken ID in " + name)
