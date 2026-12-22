class_name SaveFixtures
extends RefCounted

## Builds valid autosave snapshots and isolated stores for save component tests

## Persist keeps revisions ahead of wall clock, so revision_base() + step orders snapshots deterministically
const REVISION_LEAD_USEC: int = 3_600_000_000
const V5_SNAPSHOT_PATH: String = "res://tests/saves/v5.sav"
const V5_SLOT_INDEX: int = 321
const V5_COLLECTED_COIN_ID: StringName = &"9223372036854775807:3:d9103ed0dabbb49ecb10c6fe06faf186"


static func autosave(playthrough_id: int, auto_number: int, gold: int = 0, revision_usec: int = 0) -> SaveData:
	var data: SaveData = SaveData.new()
	data.playthrough_id = playthrough_id
	data.auto_save_number = auto_number
	data.player.gold = gold
	data.save_modified_at_usec = revision_usec
	return data


static func revision_base() -> int:
	return int(Time.get_unix_time_from_system() * 1_000_000.0) + REVISION_LEAD_USEC
