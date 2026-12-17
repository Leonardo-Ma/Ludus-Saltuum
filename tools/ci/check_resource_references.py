"""
Scenes and resources (.tscn, .tres):
- header without uid
- ext_resource without uid, or uid not matching target file
- ext_resource path not tracked or staged in git, including wrong letter case
- imported ext_resource target without tracked or staged .import file
- ExtResource or SubResource used without earlier definition, node headers included
- ext_resource or sub_resource id missing or repeated
- node unique_id repeated in same file

Scripts and shaders (.gd, .gdshader, .gdshaderinc):
- .uid sidecar not tracked or staged in git, or not holding single uid

Repository (--repository, every tracked file not matching --exclude):
- uid shared by several .uid, .import, .tscn or .tres files
- .uid or .import sidecar whose base file is not tracked or staged

Usage from repository root:
  check_resource_references.py <file>...
  check_resource_references.py --repository [--exclude <regex>]
"""

import argparse
import os
import posixpath
import re
import subprocess
import sys
from collections import defaultdict
from dataclasses import dataclass, field

TEXT_RESOURCE_EXTENSIONS: tuple[str, ...] = (".tscn", ".tres")
UID_SIDECAR_EXTENSIONS: tuple[str, ...] = (".gd", ".gdshader", ".gdshaderinc")
# Godot importer source formats, their uid lives only in .import, absent on fresh clones when never staged
IMPORTED_ASSET_EXTENSIONS: tuple[str, ...] = (
    ".png",
    ".jpg",
    ".jpeg",
    ".webp",
    ".svg",
    ".tga",
    ".bmp",
    ".exr",
    ".hdr",
    ".dds",
    ".wav",
    ".ogg",
    ".mp3",
    ".glb",
    ".gltf",
    ".fbx",
    ".obj",
    ".blend",
    ".dae",
    ".ttf",
    ".otf",
    ".woff",
    ".woff2",
    ".fnt",
    ".font",
    ".csv",
)
SIDECAR_SUFFIXES: tuple[str, ...] = (".uid", ".import")
RES_PREFIX: str = "res://"
RESOURCE_HEADER_KINDS: tuple[str, ...] = ("gd_scene", "gd_resource")

# Section headers are single lines ending in "]", quoted values may hold "]" (groups, node names)
SECTION_PATTERN: re.Pattern[str] = re.compile(r"^\[(gd_scene|gd_resource|ext_resource|sub_resource|node)\b(.*)\]\s*$")
# Unrolled escape loop, consumes runs at once instead of alternating per character over megabytes of base64 data
STRING_BODY: str = r'[^"\\]*(?:\\.[^"\\]*)*'
# Bare quoted strings are consumed whole, so key=value text inside them is never read as attribute
# Keys must follow whitespace, so suffixes like metadata/unique_id=1 are never read as unique_id
ATTRIBUTE_PATTERN: re.Pattern[str] = re.compile(rf'"{STRING_BODY}"|(?<!\S)(\w+)=(?:"({STRING_BODY})"|([^\s"\]]+))')
# Groups: ExtResource id, SubResource id, quote opening string closed on later line
# Closed strings match whole, so references and headers inside text, shader code or built-in scripts are ignored
TOKEN_PATTERN: re.Pattern[str] = re.compile(rf'ExtResource\(\s*"([^"]*)"\s*\)|SubResource\(\s*"([^"]*)"\s*\)|"{STRING_BODY}"|(")')
STRING_END_PATTERN: re.Pattern[str] = re.compile(rf'^{STRING_BODY}"')
UID_VALUE_PATTERN: re.Pattern[str] = re.compile(r"\Auid://[a-z0-9]+\Z")
SIDECAR_CONTENT_PATTERN: re.Pattern[str] = re.compile(r"\A(uid://[a-z0-9]+)\s*\Z")
IMPORT_UID_PATTERN: re.Pattern[str] = re.compile(r'^uid="(uid://[a-z0-9]+)"\s*$', re.MULTILINE)


@dataclass
class _TargetUid:
    """Uid stored for referenced file, or problem preventing other clones from resolving it"""

    uid: str | None = None
    problem: str | None = None


@dataclass
class _Context:
    tracked_paths: frozenset[str]
    target_uids: dict[str, _TargetUid] = field(default_factory=dict)


def main(arguments: list[str]) -> int:
    parser: argparse.ArgumentParser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("paths", nargs="*")
    parser.add_argument("--repository", action="store_true", help="check uid uniqueness and orphan sidecars of every tracked file")
    parser.add_argument("--exclude", type=re.compile, help="regex of tracked paths skipped by --repository")
    options: argparse.Namespace = parser.parse_args(arguments)
    if options.repository:
        errors: list[str] = _check_repository(_load_tracked_paths(), options.exclude)
    else:
        errors = _check_paths(options.paths)
    for error in errors:
        print(error)
    return 1 if errors else 0


def _check_paths(paths: list[str]) -> list[str]:
    if not paths:
        return []
    context: _Context = _Context(_load_tracked_paths())
    errors: list[str] = []
    for path in (_normalize_path(raw_path) for raw_path in paths):
        if path.endswith(UID_SIDECAR_EXTENSIONS):
            sidecar: _TargetUid = _get_target_uid(context, path)
            if sidecar.problem is not None:
                errors.append(f"{path}: {sidecar.problem}")
        elif path.endswith(TEXT_RESOURCE_EXTENSIONS):
            errors.extend(_check_text_resource(context, path))
    return errors


#region Text resources
def _check_text_resource(context: _Context, path: str) -> list[str]:
    errors: list[str] = []
    ext_lines: dict[str, int] = {}
    sub_lines: dict[str, int] = {}
    node_unique_id_lines: dict[str, int] = {}
    content: str | None = _read_file(path)
    if content is None:
        return [f"{path}: file missing from disk"]
    # Validated here too, otherwise own header uid is checked only once another file references it
    own_header: _TargetUid = _get_target_uid(context, path)
    if own_header.problem is not None:
        errors.append(f"{path}:1: {own_header.problem}")
    in_string: bool = False
    for line_number, line in enumerate(content.split("\n"), 1):
        location: str = f"{path}:{line_number}"
        scan_text: str = line
        if in_string:
            string_end: re.Match[str] | None = STRING_END_PATTERN.match(line)
            if string_end is None:
                continue
            in_string = False
            scan_text = line[string_end.end():]
        else:
            section: re.Match[str] | None = SECTION_PATTERN.match(line)
            if section is not None:
                attributes: dict[str, str] = _parse_attributes(section.group(2))
                match section.group(1):
                    case "ext_resource":
                        errors.extend(_register_id(location, "ext_resource", attributes.get("id"), ext_lines, line_number))
                        errors.extend(_check_ext_resource(context, location, attributes))
                    case "sub_resource":
                        errors.extend(_register_id(location, "sub_resource", attributes.get("id"), sub_lines, line_number))
                    case "node":
                        unique_id: str | None = attributes.get("unique_id")
                        if unique_id is not None:
                            errors.extend(_register_id(location, "node unique_id", unique_id, node_unique_id_lines, line_number))
        # Skips long mesh and array data lines, references and strings always hold quotes
        if '"' not in scan_text:
            continue
        # Node headers carry instance=ExtResource(...), so every line is scanned
        for token in TOKEN_PATTERN.finditer(scan_text):
            ext_id: str | None = token.group(1)
            sub_id: str | None = token.group(2)
            if ext_id is not None and ext_id not in ext_lines:
                errors.append(f'{location}: ExtResource("{ext_id}") has no earlier ext_resource')
            elif sub_id is not None and sub_id not in sub_lines:
                errors.append(f'{location}: SubResource("{sub_id}") has no earlier sub_resource')
            elif token.group(3) is not None:
                in_string = True
                break
    return errors


def _register_id(location: str, kind: str, resource_id: str | None, seen_lines: dict[str, int], line_number: int) -> list[str]:
    if not resource_id:
        return [f"{location}: {kind} without id"]
    if resource_id in seen_lines:
        return [f'{location}: {kind} "{resource_id}" repeats line {seen_lines[resource_id]}']
    seen_lines[resource_id] = line_number
    return []


def _check_ext_resource(context: _Context, location: str, attributes: dict[str, str]) -> list[str]:
    resource_path: str = attributes.get("path", "")
    if not resource_path.startswith(RES_PREFIX):
        return [f"{location}: ext_resource path is not res://: {resource_path}"]
    local_path: str = resource_path.removeprefix(RES_PREFIX)
    if local_path not in context.tracked_paths:
        return [f"{location}: ext_resource file not tracked or staged, check path letter case and extra / or ..: {resource_path}"]
    if not os.path.isfile(local_path):
        return [f"{location}: ext_resource file missing from disk: {resource_path}"]
    uid: str | None = attributes.get("uid")
    if uid is None:
        return [f"{location}: ext_resource without uid, open and save scene in editor: {resource_path}"]
    if not UID_VALUE_PATTERN.match(uid):
        return [f'{location}: ext_resource uid "{uid}" is malformed, open and save scene in editor: {resource_path}']
    target: _TargetUid = _get_target_uid(context, local_path)
    if target.problem is not None:
        return [f"{location}: {target.problem}"]
    if target.uid is not None and target.uid != uid:
        return [f"{location}: ext_resource uid {uid} differs from {target.uid}: {resource_path}"]
    return []


def _parse_attributes(text: str) -> dict[str, str]:
    attributes: dict[str, str] = {}
    for match in ATTRIBUTE_PATTERN.finditer(text):
        if match.group(1) is not None:
            attributes[match.group(1)] = match.group(2) if match.group(2) is not None else match.group(3)
    return attributes


def _parse_header_uid(content: str) -> str:
    """Empty when first line is not gd_scene or gd_resource header or has no uid"""
    header: re.Match[str] | None = SECTION_PATTERN.match(content.partition("\n")[0])
    if header is None or header.group(1) not in RESOURCE_HEADER_KINDS:
        return ""
    return _parse_attributes(header.group(2)).get("uid", "")
#endregion


#region Target uids
def _get_target_uid(context: _Context, local_path: str) -> _TargetUid:
    """Reads uid only from tracked or staged metadata, untracked files never reach other clones"""
    if local_path not in context.target_uids:
        context.target_uids[local_path] = _read_target_uid(context, local_path)
    return context.target_uids[local_path]


def _read_target_uid(context: _Context, local_path: str) -> _TargetUid:
    if local_path.endswith(TEXT_RESOURCE_EXTENSIONS):
        content: str | None = _read_file(local_path)
        if content is None:
            return _TargetUid(problem=f"{local_path} missing from disk")
        header_uid: str = _parse_header_uid(content)
        if not UID_VALUE_PATTERN.match(header_uid):
            return _TargetUid(problem=f"{local_path} header has no valid uid, open and save it in editor")
        return _TargetUid(uid=header_uid)

    if local_path.endswith(UID_SIDECAR_EXTENSIONS):
        sidecar_path: str = local_path + ".uid"
        if sidecar_path not in context.tracked_paths:
            return _TargetUid(problem=f"{sidecar_path} not tracked or staged, open project in editor and stage it")
        sidecar_content: str | None = _read_file(sidecar_path)
        if sidecar_content is None:
            return _TargetUid(problem=f"{sidecar_path} missing from disk")
        sidecar_uid: re.Match[str] | None = SIDECAR_CONTENT_PATTERN.match(sidecar_content)
        if sidecar_uid is None:
            return _TargetUid(problem=f"{sidecar_path} does not hold single uid, restore it from editor")
        return _TargetUid(uid=sidecar_uid.group(1))

    import_path: str = local_path + ".import"
    if import_path in context.tracked_paths:
        import_content: str | None = _read_file(import_path)
        if import_content is None:
            return _TargetUid(problem=f"{import_path} missing from disk")
        import_uid: re.Match[str] | None = IMPORT_UID_PATTERN.search(import_content)
        if import_uid is None:
            return _TargetUid(problem=f"{import_path} has no uid, reimport it in editor")
        return _TargetUid(uid=import_uid.group(1))
    # Disk check still catches importer formats missing from IMPORTED_ASSET_EXTENSIONS on local runs
    if local_path.lower().endswith(IMPORTED_ASSET_EXTENSIONS) or os.path.isfile(import_path):
        return _TargetUid(problem=f"{import_path} not tracked or staged, open project in editor and stage it")
    # Binary resources and files without uid metadata
    return _TargetUid()
#endregion


#region Repository
def _check_repository(tracked_paths: frozenset[str], exclude: re.Pattern[str] | None) -> list[str]:
    """Needs whole index at once, pre-commit splits passed files across parallel processes"""
    errors: list[str] = []
    uid_owners: defaultdict[str, list[str]] = defaultdict(list)
    for path in sorted(tracked_paths):
        if exclude is not None and exclude.search(path):
            continue
        if path.endswith(SIDECAR_SUFFIXES) and path.rpartition(".")[0] not in tracked_paths:
            errors.append(f"{path}: base file not tracked or staged, delete sidecar together with its file")
        uid: str | None = _read_own_uid(path)
        if uid is not None:
            uid_owners[uid].append(path)
    for uid, owners in uid_owners.items():
        if len(owners) > 1:
            errors.append(f"{uid} shared by {', '.join(owners)}, duplicate files inside editor")
    return errors


def _read_own_uid(path: str) -> str | None:
    """Malformed or missing uids are left to per-file checks"""
    if not path.endswith(SIDECAR_SUFFIXES + TEXT_RESOURCE_EXTENSIONS):
        return None
    content: str | None = _read_file(path)
    if content is None:
        return None
    if path.endswith(".uid"):
        sidecar_uid: re.Match[str] | None = SIDECAR_CONTENT_PATTERN.match(content)
        return sidecar_uid.group(1) if sidecar_uid else None
    if path.endswith(".import"):
        import_uid: re.Match[str] | None = IMPORT_UID_PATTERN.search(content)
        return import_uid.group(1) if import_uid else None
    header_uid: str = _parse_header_uid(content)
    return header_uid if UID_VALUE_PATTERN.match(header_uid) else None
#endregion


#region Paths
def _load_tracked_paths() -> frozenset[str]:
    """Loads index once instead of one git call per path, staged files included"""
    output: str = subprocess.run(
        ["git", "ls-files", "--cached", "-z"],
        capture_output=True,
        check=True,
        encoding="utf-8",
    ).stdout
    return frozenset(path for path in output.split("\0") if path)


def _read_file(path: str) -> str | None:
    """Returns None for files deleted from disk while still indexed (manual runs with unstaged deletions)"""
    try:
        with open(path, encoding="utf-8") as file:
            content: str = file.read()
    except FileNotFoundError:
        return None
    except UnicodeDecodeError as error:
        # Decode traceback omits file path
        sys.exit(f"{path}: not valid UTF-8, {error.reason} at byte {error.start}")
    # Godot never writes BOM, stripping it silently would hide external editor rewrite
    if content.startswith("\ufeff"):
        sys.exit(f"{path}: starts with UTF-8 BOM, save without BOM")
    return content


def _normalize_path(path: str) -> str:
    """Matches git index form for manual runs with backslashes or leading ./"""
    return posixpath.normpath(path.replace("\\", "/"))
#endregion


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
