class_name SaveSchemaMigration
extends RefCounted

## Upgrades parsed JSON snapshot fields one schema version at a time before typed decoding

## Oldest supported schema, earlier saves belong to incompatible save storage
const MIN_SUPPORTED_VERSION: int = 5
## Increases for incompatible released schema changes so older builds protect newer snapshots
const CURRENT_VERSION: int = 5


## Mutates document in memory. Discard it if any migration fails
static func upgrade(document: Dictionary, version: int) -> bool:
	if version < MIN_SUPPORTED_VERSION or version > CURRENT_VERSION:
		return false
	return _apply_steps(document, version, CURRENT_VERSION, _steps())


## Each key is the source version. Each step owns its released field names and default values
## Preserve existing saved values when incompatible transformations are needed
static func _steps() -> Dictionary[int, Callable]:
	return { }


static func _apply_steps(document: Dictionary, version: int, target_version: int, steps: Dictionary[int, Callable]) -> bool:
	for source_version: int in range(version, target_version):
		var step: Callable = steps.get(source_version, Callable())
		if not step.is_valid() or step.call(document) != true:
			return false
	return true
