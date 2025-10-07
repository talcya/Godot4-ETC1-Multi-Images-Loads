## Godot 4.4
## Enhanced Atlas Registry with support for "id" and "hash" fields.
## This script manages texture atlases by scanning JSON files in a specified directory.
## Each JSON file contains an array of region entries, each with a dynamic name key, rect, page, atlas, metadata, tags, id, and hash.
## It builds various indexes for fast lookups and provides utility functions for querying and managing the registry.
##
## Key Improvements in this Revamp:
## - Added typed variables for better type safety and readability (Godot 4+ feature).
## - Improved error handling with more specific warnings and optional strict mode.
## - Added manual entry addition/removal for dynamic use cases (e.g., runtime modifications).
## - New queries: search by metadata key/value, get all unique tags, validate entries.
## - Memory management: functions to unload textures and clear caches.
## - Signals for entry added/removed to allow reactive UI or logic.
## - Recursive directory scanning option.
## - Duplicate ID handling with warnings and optional override.
## - Performance: Lazy loading of textures remains, but added batch preloading.
## - Comments: Inline explanations for clarity.

#class_name AtlasRegistry
extends Node

signal scan_started()
signal scan_completed(total_entries: int, json_files: int)
signal entry_added(name: StringName)  # NEW: Signal when an entry is added (via scan or manual).
signal entry_removed(name: StringName)  # NEW: Signal when an entry is removed.

@export var atlases_dir: String = "res://atlases"  # Directory to scan for JSON files.
@export var autoscan_on_ready: bool = true  # Automatically scan on _ready() if true.
@export var cache_region_textures: bool = true  # Cache AtlasTexture instances for regions.
@export var preload_atlas_textures: bool = false  # Preload all base atlas textures during scan.
@export var recursive_scan: bool = false  # NEW: Scan subdirectories recursively.
@export var strict_mode: bool = false  # NEW: If true, errors on missing required fields instead of warnings.
@export var allow_duplicate_ids: bool = true  # NEW: If false, skips entries with duplicate IDs.

# --- Core Data Structures (Typed for Safety) ---
var _entries_by_name: Dictionary = {}  # name:StringName -> Entry:Dictionary
#Dictionary: _entries_by_name : 
#{ 
	#"name": "myimage_1", 
	#"rect": [P: (1, 1), S: (200, 200)], 
	#"page": 1, 
	#"atlas_filename": "myimage_atlas.png", 
	#"atlas_path": "res://atlases/myimage_atlas.png", 
	#"json_path": "res://atlases/myimage_atlas.json", 
	#"json_base": "myimage_atlas", 
	#"metadata": { "nice_one": "yes" }, 
	#"tags": [], 
	#"id": "", 
	#"hash": "" }
var _textures_by_atlas: Dictionary = {}  # atlas_path:String -> Texture2D
var _region_cache: Dictionary = {}  # name:StringName -> AtlasTexture

# --- Secondary Indexes ---
var _names_by_json: Dictionary = {}  # json_base:String -> PackedStringArray of names
#Dictionary: _names_by_json : ["myimage_1", "myimage_2", "myimage_3", "myimage_4",...]
var _names_by_atlas: Dictionary = {}  # atlas_filename:String -> PackedStringArray of names
#Dictionary: _names_by_atlas : ["myimage_1", "myimage_2", "myimage_3", ...]
var _names_by_page_global: Dictionary = {}  # page:int -> PackedStringArray of names
#Dictionary: _names_by_page_global : ["myimage_1", "myimage_2", ...]
var _pages_by_json: Dictionary = {}  # json_base:String -> PackedInt32Array of pages
#Dictionary: _pages_by_json : [1, 2]
var _names_by_tag: Dictionary = {}  # tag:String -> PackedStringArray of names
#Dictionary: _names_by_tag : ["myimage_2"]
var _names_by_metadata_key: Dictionary = {}  # NEW: metadata_key:String -> PackedStringArray of names with that key
#Dictionary: _names_by_metadata_key : ["myimage_1"]

# --- ID/Hash Indexes ---
var _name_by_id: Dictionary = {}  # id:String -> name:String
var _names_by_hash: Dictionary = {}  # hash:String -> PackedStringArray of names

const _RESERVED_KEYS: PackedStringArray = ["page", "atlas", "metadata", "tags", "id", "hash"]  # Reserved JSON keys (not region names).

func _ready() -> void:
	if autoscan_on_ready:
		scan()
	print(stats())

# ------------------------------------------------------------------------------
# Public API: Scanning and Management
# ------------------------------------------------------------------------------

## Scans the atlases_dir for JSON files and indexes them.
## Emits scan_started and scan_completed signals.
func scan() -> void:
	emit_signal("scan_started")
	_clear_all()

	var dir: DirAccess = DirAccess.open(atlases_dir)
	if dir == null:
		push_error("AtlasRegistry: Cannot open directory: %s" % atlases_dir)
		emit_signal("scan_completed", 0, 0)
		return

	var json_files_found: int = 0
	if recursive_scan:
		_scan_directory_recursive(dir, atlases_dir)  # NEW: Recursive scanning if enabled.
	else:
		_scan_directory_non_recursive(dir)

	if preload_atlas_textures:
		_preload_all_atlases()  # NEW: Batch preload if enabled.

	emit_signal("scan_completed", _entries_by_name.size(), json_files_found)

## NEW: Manually add a single entry to the registry (useful for runtime additions).
## Entry dict should match the structure from JSON parsing.
func add_entry(entry: Dictionary) -> void:
	var name_sn: StringName = StringName(entry.name)
	if _entries_by_name.has(name_sn):
		push_warning("AtlasRegistry: Entry '%s' already exists. Overriding." % entry.name)
		remove_entry(String(entry.name))  # Clean up old one first.

	_entries_by_name[name_sn] = entry

	# Update indexes.
	_map_append_array(_names_by_json, entry.json_base, entry.name)
	_map_append_array(_names_by_atlas, entry.atlas_filename, entry.name)
	_map_append_array(_names_by_page_global, entry.page, entry.name)
	_add_page_to_json(entry.json_base, entry.page)
	for t in entry.tags:
		_map_append_array(_names_by_tag, String(t), entry.name)
	# NEW: Index metadata keys.
	for mk in entry.metadata.keys():
		_map_append_array(_names_by_metadata_key, String(mk), entry.name)
	if entry.id != "":
		if _name_by_id.has(entry.id) and not allow_duplicate_ids:
			push_warning("AtlasRegistry: Duplicate ID '%s' for '%s'. Skipping." % [entry.id, entry.name])
			_entries_by_name.erase(name_sn)
			return
		_name_by_id[entry.id] = entry.name
	if entry.hash != "":
		_map_append_array(_names_by_hash, entry.hash, entry.name)

	emit_signal("entry_added", name_sn)
	if preload_atlas_textures:
		_load_base_texture(entry.atlas_path)

## NEW: Remove an entry by name and update all indexes.
func remove_entry(name: String) -> void:
	var name_sn: StringName = StringName(name)
	if not _entries_by_name.has(name_sn):
		return

	var entry: Dictionary = _entries_by_name[name_sn]
	_entries_by_name.erase(name_sn)
	_region_cache.erase(name_sn)

	# Remove from indexes.
	_remove_from_array(_names_by_json, entry.json_base, name)
	_remove_from_array(_names_by_atlas, entry.atlas_filename, name)
	_remove_from_array(_names_by_page_global, entry.page, name)
	_remove_page_from_json_if_empty(entry.json_base, entry.page)
	for t in entry.tags:
		_remove_from_array(_names_by_tag, String(t), name)
	for mk in entry.metadata.keys():
		_remove_from_array(_names_by_metadata_key, String(mk), name)
	if entry.id != "":
		_name_by_id.erase(entry.id)
	if entry.hash != "":
		_remove_from_array(_names_by_hash, entry.hash, name)

	emit_signal("entry_removed", name_sn)

## NEW: Validate all entries (check for missing fields, invalid rects, etc.).
## Returns an array of warning strings.
func validate_entries() -> PackedStringArray:
	var warnings: PackedStringArray = []
	for name_sn in _entries_by_name.keys():
		var entry: Dictionary = _entries_by_name[name_sn]
		if entry.rect.size.x <= 0 or entry.rect.size.y <= 0:
			warnings.append("Invalid rect size for '%s'" % name_sn)
		if entry.atlas_path == "":
			warnings.append("Missing atlas_path for '%s'" % name_sn)
		# Could add more checks, e.g., load texture and verify rect bounds (expensive).
	return warnings

# ------------------------------------------------------------------------------
# Public API: Queries (Existing + New)
# ------------------------------------------------------------------------------

func has(name: String) -> bool:
	return _entries_by_name.has(StringName(name))

func get_region_texture(name: String) -> Texture2D:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return null

	if cache_region_textures and _region_cache.has(key):
		return _region_cache[key]

	var e: Dictionary = _entries_by_name[key]
	var base_tex: Texture2D = _load_base_texture(e.atlas_path)
	if base_tex == null:
		return null

	var at: AtlasTexture = AtlasTexture.new()
	at.atlas = base_tex
	at.region = Rect2(e.rect.position, e.rect.size)  # Convert Rect2i to Rect2.
	if cache_region_textures:
		_region_cache[key] = at
	return at

func get_region_rect(name: String) -> Rect2i:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return Rect2i()
	return _entries_by_name[key].rect

func get_metadata(name: String) -> Dictionary:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return {}
	return _entries_by_name[key].metadata

func get_tags(name: String) -> PackedStringArray:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return PackedStringArray()
	return _entries_by_name[key].tags

func get_page(name: String) -> int:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return -1
	return int(_entries_by_name[key].page)

func get_atlas_filename(name: String) -> String:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return ""
	return String(_entries_by_name[key].atlas_filename)

func get_atlas_path(name: String) -> String:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return ""
	return String(_entries_by_name[key].atlas_path)

func list_names() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	out.resize(_entries_by_name.size())
	var i: int = 0
	for k in _entries_by_name.keys():
		out[i] = String(k)
		i += 1
	return out

func names_from_json(json_key: String) -> PackedStringArray:
	var jb: String = _normalize_json_key(json_key)
	if _names_by_json.has(jb):
		return _names_by_json[jb]
	return PackedStringArray()

func names_from_atlas(atlas_filename: String) -> PackedStringArray:
	if _names_by_atlas.has(atlas_filename):
		return _names_by_atlas[atlas_filename]
	return PackedStringArray()

func names_from_page(page: int) -> PackedStringArray:
	if _names_by_page_global.has(page):
		return _names_by_page_global[page]
	return PackedStringArray()

func pages_in_json(json_key: String) -> PackedInt32Array:
	var jb: String = _normalize_json_key(json_key)
	if _pages_by_json.has(jb):
		return _pages_by_json[jb]
	return PackedInt32Array()

func names_with_tag(tag: String) -> PackedStringArray:
	var t: String = tag.strip_edges()
	if _names_by_tag.has(t):
		return _names_by_tag[t]
	for k in _names_by_tag.keys():
		if String(k).casecmp_to(t) == 0:
			return _names_by_tag[k]
	return PackedStringArray()

## NEW: Get all names that have a specific metadata key.
func names_with_metadata_key(key: String) -> PackedStringArray:
	var mk: String = key.strip_edges()
	if _names_by_metadata_key.has(mk):
		return _names_by_metadata_key[mk]
	return PackedStringArray()

## NEW: Get all names where a metadata key matches a value (exact match).
func names_with_metadata_value(key: String, value: Variant) -> PackedStringArray:
	var out: PackedStringArray = []
	for name in names_with_metadata_key(key):
		var meta: Dictionary = get_metadata(name)
		if meta.get(key) == value:
			out.append(name)
	return out

## NEW: Get all unique tags across all entries.
func all_unique_tags() -> PackedStringArray:
	var tags: PackedStringArray = []
	var seen: Dictionary = {}
	for t in _names_by_tag.keys():
		if not seen.has(t):
			tags.append(t)
			seen[t] = true
	return tags

func find_names(substring: String, case_sensitive: bool = false) -> PackedStringArray:
	var needle: String = substring if case_sensitive else substring.to_lower()
	var out: PackedStringArray = []
	for k in _entries_by_name.keys():
		var s: String = String(k)
		var h: String = s if case_sensitive else s.to_lower()
		if h.find(needle) >= 0:
			out.append(s)
	return out

func find_names_regex(pattern: String) -> PackedStringArray:
	var re: RegEx = RegEx.new()
	if re.compile(pattern) != OK:
		push_warning("AtlasRegistry: Invalid regex: %s" % pattern)
		return PackedStringArray()
	var out: PackedStringArray = []
	for k in _entries_by_name.keys():
		if re.search(String(k)) != null:
			out.append(String(k))
	return out

func textures_from_json(json_key: String) -> Dictionary:
	return _build_texture_map(names_from_json(json_key))

func textures_from_page(page: int) -> Dictionary:
	return _build_texture_map(names_from_page(page))

func textures_from_atlas(atlas_filename: String) -> Dictionary:
	return _build_texture_map(names_from_atlas(atlas_filename))

func get_region_image(name: String) -> Image:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return null
	var e: Dictionary = _entries_by_name[key]
	var base_tex: Texture2D = _load_base_texture(e.atlas_path)
	if base_tex == null:
		return null
	var img: Image = base_tex.get_image()
	if img == null:
		return null
	var rect: Rect2i = e.rect
	var out: Image = Image.create(rect.size.x, rect.size.y, false, img.get_format())
	out.blit_rect(img, rect, Vector2i.ZERO)
	return out

func get_region_image_texture(name: String) -> ImageTexture:
	var img: Image = get_region_image(name)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)

func stats() -> Dictionary:
	#print(_entries_by_name.get("myimage_1"))
	#print_one_item_from_dictionaries()
	return {
		"entries": _entries_by_name.size(),
		"json_files": _names_by_json.size(),
		"atlases_loaded": _textures_by_atlas.size(),
		"cache_regions": cache_region_textures,
		"unique_ids": _name_by_id.size(),
		"unique_hashes": _names_by_hash.size(),
		"unique_tags": all_unique_tags().size(),  # NEW: Include tag count.
	}

func clear_region_cache() -> void:
	_region_cache.clear()

## NEW: Unload all loaded atlas textures to free memory.
func unload_all_textures() -> void:
	_textures_by_atlas.clear()

func get_entry(name: String) -> Dictionary:
	var key: StringName = StringName(name)
	return _entries_by_name.get(key, {})

# ------------------------------------------------------------------------------
# Public API: ID/Hash Queries
# ------------------------------------------------------------------------------

func get_id(name: String) -> String:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return ""
	return String(_entries_by_name[key].id)

func get_hash(name: String) -> String:
	var key: StringName = StringName(name)
	if not _entries_by_name.has(key):
		return ""
	return String(_entries_by_name[key].hash)

func find_name_by_id(id: String) -> String:
	return String(_name_by_id.get(id, ""))

func get_region_texture_by_id(id: String) -> Texture2D:
	var name: String = find_name_by_id(id)
	if name == "":
		return null
	return get_region_texture(name)

func names_with_hash(hash_value: String) -> PackedStringArray:
	return _names_by_hash.get(hash_value, PackedStringArray())

func find_names_by_hash_prefix(prefix: String) -> PackedStringArray:
	var p: String = prefix.strip_edges()
	var out: PackedStringArray = []
	if p == "":
		return out
	for h in _names_by_hash.keys():
		if String(h).begins_with(p):
			for n in _names_by_hash[h]:
				out.append(n)
	return out

func group_by_hash() -> Dictionary:
	var out: Dictionary = {}
	for h in _names_by_hash.keys():
		out[h] = _names_by_hash[h].duplicate()
	return out

# ------------------------------------------------------------------------------
# Internals
# ------------------------------------------------------------------------------

func _clear_all() -> void:
	_entries_by_name.clear()
	_textures_by_atlas.clear()
	_region_cache.clear()
	_names_by_json.clear()
	_names_by_atlas.clear()
	_names_by_page_global.clear()
	_pages_by_json.clear()
	_names_by_tag.clear()
	_names_by_metadata_key.clear()  # NEW
	_name_by_id.clear()
	_names_by_hash.clear()

## NEW: Non-recursive scan of a single directory.
func _scan_directory_non_recursive(dir: DirAccess) -> int:
	var json_files_found: int = 0
	dir.list_dir_begin()
	while true:
		var fname: String = dir.get_next()
		if fname == "":
			break
		if dir.current_is_dir():
			continue
		if fname.to_lower().ends_with(".json"):
			json_files_found += 1
			_index_json(atlases_dir.path_join(fname))
	dir.list_dir_end()
	return json_files_found

## NEW: Recursive scan helper.
func _scan_directory_recursive(dir: DirAccess, current_path: String) -> int:
	var json_files_found: int = 0
	dir.list_dir_begin()
	while true:
		var fname: String = dir.get_next()
		if fname == "":
			break
		var full_path: String = current_path.path_join(fname)
		if dir.current_is_dir():
			if fname == "." or fname == "..":
				continue
			var sub_dir: DirAccess = DirAccess.open(full_path)
			if sub_dir != null:
				json_files_found += _scan_directory_recursive(sub_dir, full_path)
			continue
		if fname.to_lower().ends_with(".json"):
			json_files_found += 1
			_index_json(full_path)
	dir.list_dir_end()
	return json_files_found

func _index_json(json_path: String) -> void:
	var text: String = FileAccess.get_file_as_string(json_path)
	if text == "":
		push_warning("AtlasRegistry: Empty or unreadable JSON: %s" % json_path)
		return

	var parse_result = JSON.parse_string(text)
	if typeof(parse_result) != TYPE_ARRAY:
		push_warning("AtlasRegistry: Top-level JSON must be an array: %s" % json_path)
		return

	var data: Array = parse_result
	var json_file: String = json_path.get_file()
	var json_base: String = json_file.get_basename()

	for item in data:
		if typeof(item) != TYPE_DICTIONARY:
			continue

		var name_key: String = _extract_dynamic_name_key(item)
		if name_key == "":
			push_warning("AtlasRegistry: Could not find region name key in %s" % json_path)
			continue

		var rect_dict: Dictionary = item.get(name_key, {})
		var page: int = int(item.get("page", 0))
		var atlas_filename: String = String(item.get("atlas", ""))
		var metadata: Dictionary = item.get("metadata", {})
		var tags: PackedStringArray = PackedStringArray(item.get("tags", []))
		var id_str: String = String(item.get("id", ""))
		var hash_str: String = String(item.get("hash", ""))

		# Required field checks.
		if atlas_filename == "":
			var msg: String = "Entry '%s' missing 'atlas' in %s" % [name_key, json_path]
			if strict_mode:
				push_error("AtlasRegistry: " + msg)
				continue
			else:
				push_warning("AtlasRegistry: " + msg)
				continue

		var x: int = int(rect_dict.get("x", 0))
		var y: int = int(rect_dict.get("y", 0))
		var w: int = int(rect_dict.get("w", 0))
		var h: int = int(rect_dict.get("h", 0))
		if w <= 0 or h <= 0:
			var msg: String = "Invalid rect dimensions for '%s' in %s" % [name_key, json_path]
			if strict_mode:
				push_error("AtlasRegistry: " + msg)
				continue
			else:
				push_warning("AtlasRegistry: " + msg)

		var rect: Rect2i = Rect2i(Vector2i(x, y), Vector2i(w, h))
		var atlas_path: String = atlases_dir.path_join(atlas_filename) if not recursive_scan else json_path.get_base_dir().path_join(atlas_filename)  # Adjust for recursive paths.

		var entry: Dictionary = {
			"name": name_key,
			"rect": rect,
			"page": page,
			"atlas_filename": atlas_filename,
			"atlas_path": atlas_path,
			"json_path": json_path,
			"json_base": json_base,
			"metadata": metadata,
			"tags": tags,
			"id": id_str,
			"hash": hash_str,
		}

		add_entry(entry)  # Use the new add_entry to handle indexing and signals.

## NEW: Preload all unique atlas textures in batch.
func _preload_all_atlases() -> void:
	var unique_atlases: Dictionary = {}
	for entry in _entries_by_name.values():
		unique_atlases[entry.atlas_path] = true
	for atlas_path in unique_atlases.keys():
		_load_base_texture(atlas_path)

func _extract_dynamic_name_key(d: Dictionary) -> String:
	for k in d.keys():
		var ks: String = String(k)
		if not _RESERVED_KEYS.has(ks):
			return ks
	return ""

func _add_page_to_json(json_base: String, page: int) -> void:
	var arr: PackedInt32Array = _pages_by_json.get(json_base, PackedInt32Array())
	if arr.find(page) == -1:
		arr.append(page)
		_pages_by_json[json_base] = arr

## NEW: Remove page from json if no more names left.
func _remove_page_from_json_if_empty(json_base: String, page: int) -> void:
	if _pages_by_json.has(json_base):
		var arr: PackedInt32Array = _pages_by_json[json_base]
		var idx: int = arr.find(page)
		if idx != -1:
			arr.remove_at(idx)
			if arr.is_empty():
				_pages_by_json.erase(json_base)

func _map_append_array(map: Dictionary, key: Variant, value: String) -> void:
	var arr: PackedStringArray = map.get(key, PackedStringArray())
	arr.append(value)
	map[key] = arr

## NEW: Remove value from array in map, erase key if empty.
func _remove_from_array(map: Dictionary, key: Variant, value: String) -> void:
	if map.has(key):
		var arr: PackedStringArray = map[key]
		var idx: int = arr.find(value)
		if idx != -1:
			arr.remove_at(idx)
			if arr.is_empty():
				map.erase(key)

func _load_base_texture(atlas_path: String) -> Texture2D:
	if _textures_by_atlas.has(atlas_path):
		return _textures_by_atlas[atlas_path]
	if not ResourceLoader.exists(atlas_path):
		push_error("AtlasRegistry: Atlas not found: %s" % atlas_path)
		return null
	var tex: Resource = ResourceLoader.load(atlas_path)
	var t2d: Texture2D = tex as Texture2D
	if t2d == null:
		push_error("AtlasRegistry: Atlas is not a Texture2D: %s" % atlas_path)
		return null
	_textures_by_atlas[atlas_path] = t2d
	return t2d

func _build_texture_map(names: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	for n in names:
		var t: Texture2D = get_region_texture(n)
		if t != null:
			out[n] = t
	return out

func _normalize_json_key(key_or_path: String) -> String:
	var p: String = key_or_path
	if p.begins_with("res://"):
		p = p.get_file()
	if p.to_lower().ends_with(".json"):
		p = p.get_basename()
	return p

func print_one_item_from_dictionaries():
	# List of all dictionaries with their names
	var dictionaries = {
		"_entries_by_name": _entries_by_name,
		"_textures_by_atlas": _textures_by_atlas,
		"_region_cache": _region_cache,
		"_names_by_json": _names_by_json,
		"_names_by_atlas": _names_by_atlas,
		"_names_by_page_global": _names_by_page_global,
		"_pages_by_json": _pages_by_json,
		"_names_by_tag": _names_by_tag,
		"_names_by_metadata_key": _names_by_metadata_key,
		"_name_by_id": _name_by_id,
		"_names_by_hash": _names_by_hash
	}
	print(_pages_by_json)
	# Iterate through each dictionary
	for dict_name in dictionaries.keys():
		var dict = dictionaries[dict_name]
		
		# Check if the dictionary has at least one key
		if dict.keys().size() > 0:
			var first_key = dict.keys()[0]
			var item = dict[first_key]
			print("Dictionary: ", dict_name, " - First Key: ", first_key, " - Item: ", item)
