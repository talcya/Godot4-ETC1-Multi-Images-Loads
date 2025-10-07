## Godot 4.4
## Atlas registry with support for "id" and "hash" fields.
## New lookups:
##   - get_id(name: String) -> String
##   - get_hash(name: String) -> String
##   - find_name_by_id(id: String) -> String
##   - get_region_texture_by_id(id: String) -> Texture2D
##   - names_with_hash(hash: String) -> PackedStringArray
##   - find_names_by_hash_prefix(prefix: String) -> PackedStringArray
##   - group_by_hash() -> Dictionary (hash -> names[])
##
## JSON item example:
## {
##   "myimage_617": {"x":3217,"y":2011,"w":200,"h":200},
##   "page":2,
##   "atlas":"myimage_atlas_2.png",
##   "metadata":{},
##   "tags":[],
##   "id":"1758316693098-fb15f9da32234727a3d7a392755e5d53",
##   "hash":"9b312f0b6ba7f8a2a512-532665bb855bc1ad41d9"
## }

#class_name AtlasRegistry
extends Node

signal scan_started()
signal scan_completed(total_entries: int, json_files: int)

@export var atlases_dir: String = "res://atlases"
@export var autoscan_on_ready: bool = true
@export var cache_region_textures: bool = true
@export var preload_atlas_textures: bool = false

# --- core indexes ---
var _entries_by_name: Dictionary = {}       # name:StringName -> Entry(Dict)
var _textures_by_atlas: Dictionary = {}     # atlas_path -> Texture2D
var _region_cache: Dictionary = {}          # name -> AtlasTexture

# --- secondary indexes for fast queries ---
var _names_by_json: Dictionary = {}         # json_base -> PackedStringArray of names
var _names_by_atlas: Dictionary = {}        # atlas_filename -> PackedStringArray of names
var _names_by_page_global: Dictionary = {}  # page -> PackedStringArray of names
var _pages_by_json: Dictionary = {}         # json_base -> PackedInt32Array
var _names_by_tag: Dictionary = {}          # tag -> PackedStringArray of names

# NEW: id/hash indexes
var _name_by_id: Dictionary = {}            # id -> name (String)
var _names_by_hash: Dictionary = {}         # hash -> PackedStringArray of names

const _RESERVED := ["page", "atlas", "metadata", "tags", "id", "hash"]

func _ready() -> void:
	if autoscan_on_ready:
		scan()
	print(stats())

# ------------------------------------------------------------------------------

func scan() -> void:
	emit_signal("scan_started")
	_clear_all()

	var dir := DirAccess.open(atlases_dir)
	if dir == null:
		push_error("AtlasRegistry: cannot open directory: %s" % atlases_dir)
		emit_signal("scan_completed", 0, 0)
		return

	dir.list_dir_begin()
	var files_found := 0
	while true:
		var fname := dir.get_next()
		if fname == "":
			break
		if dir.current_is_dir():
			continue
		if fname.to_lower().ends_with(".json"):
			files_found += 1
			_index_json(atlases_dir.path_join(fname))
	dir.list_dir_end()

	if preload_atlas_textures:
		for entry_name in _entries_by_name.keys():
			var e: Dictionary = _entries_by_name[entry_name]
			_load_base_texture(e.atlas_path)

	emit_signal("scan_completed", _entries_by_name.size(), files_found)

# --- public API (existing) ----------------------------------------------------

func has(name: String) -> bool:
	return _entries_by_name.has(StringName(name))

func get_region_texture(name: String) -> Texture2D:
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return null

	if cache_region_textures and _region_cache.has(key):
		return _region_cache[key]

	var e: Dictionary = _entries_by_name[key]
	var base_tex := _load_base_texture(e.atlas_path)
	if base_tex == null:
		return null

	var at := AtlasTexture.new()
	at.atlas = base_tex
	at.region = Rect2(e.rect.position, e.rect.size) # Rect2 from Rect2i
	if cache_region_textures:
		_region_cache[key] = at
	return at

func get_region_rect(name: String) -> Rect2i:
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return Rect2i()
	return _entries_by_name[key].rect

func get_metadata(name: String) -> Dictionary:
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return {}
	return _entries_by_name[key].metadata

func get_tags(name: String) -> PackedStringArray:
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return PackedStringArray()
	return _entries_by_name[key].tags

func get_page(name: String) -> int:
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return -1
	return int(_entries_by_name[key].page)

func get_atlas_filename(name: String) -> String:
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return ""
	return String(_entries_by_name[key].atlas_filename)

func get_atlas_path(name: String) -> String:
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return ""
	return String(_entries_by_name[key].atlas_path)

func list_names() -> PackedStringArray:
	var out := PackedStringArray()
	out.resize(_entries_by_name.size())
	var i := 0
	for k in _entries_by_name.keys():
		out[i] = String(k)
		i += 1
	return out

func names_from_json(json_key: String) -> PackedStringArray:
	var jb := _normalize_json_key(json_key)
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
	var jb := _normalize_json_key(json_key)
	if _pages_by_json.has(jb):
		return _pages_by_json[jb]
	return PackedInt32Array()

func names_with_tag(tag: String) -> PackedStringArray:
	var t := tag.strip_edges()
	if _names_by_tag.has(t):
		return _names_by_tag[t]
	for k in _names_by_tag.keys():
		if String(k).casecmp_to(t) == 0:
			return _names_by_tag[k]
	return PackedStringArray()

func find_names(substring: String, case_sensitive: bool = false) -> PackedStringArray:
	var needle := substring if case_sensitive else substring.to_lower()
	var out := PackedStringArray()
	for k in _entries_by_name.keys():
		var s := String(k)
		var h := s if case_sensitive else s.to_lower()
		if h.find(needle) >= 0:
			out.append(s)
	return out

func find_names_regex(pattern: String) -> PackedStringArray:
	var re := RegEx.new()
	if re.compile(pattern) != OK:
		push_warning("AtlasRegistry: invalid regex: %s" % pattern)
		return PackedStringArray()
	var out := PackedStringArray()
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
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return null
	var e: Dictionary = _entries_by_name[key]
	var base_tex := _load_base_texture(e.atlas_path)
	if base_tex == null:
		return null
	var img := base_tex.get_image()
	if img == null:
		return null
	var rect: Rect2i = e.rect
	var out := Image.create(rect.size.x, rect.size.y, false, img.get_format())
	out.blit_rect(img, rect, Vector2i.ZERO)
	return out

func get_region_image_texture(name: String) -> ImageTexture:
	var img := get_region_image(name)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)

func stats() -> Dictionary:
	return {
		"entries": _entries_by_name.size(),
		"json_files": _names_by_json.size(),
		"atlases_loaded": _textures_by_atlas.size(),
		"cache_regions": cache_region_textures,
		"unique_ids": _name_by_id.size(),
		"unique_hashes": _names_by_hash.size(),
	}

func clear_region_cache() -> void:
	_region_cache.clear()

## NEW: expose raw entry if you want everything at once.
func get_entry(name: String) -> Dictionary:
	var key := StringName(name)
	return _entries_by_name.get(key, {})

# --- NEW: id/hash API ---------------------------------------------------------

## Returns the 'id' field for a region ("" if missing).
func get_id(name: String) -> String:
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return ""
	return String(_entries_by_name[key].id)

## Returns the 'hash' field for a region ("" if missing).
func get_hash(name: String) -> String:
	var key := StringName(name)
	if not _entries_by_name.has(key):
		return ""
	return String(_entries_by_name[key].hash)

## Find a region name by a unique id. Returns "" if not found.
func find_name_by_id(id: String) -> String:
	return String(_name_by_id.get(id, ""))

## Get a region texture by id directly.
func get_region_texture_by_id(id: String) -> Texture2D:
	var name := find_name_by_id(id)
	if name == "":
		return null
	return get_region_texture(name)

## Get all names that share the same hash (in case multiple items intentionally share content).
func names_with_hash(hash_value: String) -> PackedStringArray:
	return _names_by_hash.get(hash_value, PackedStringArray())

## Prefix search on hash (useful if you store long hashes but want quick matches).
func find_names_by_hash_prefix(prefix: String) -> PackedStringArray:
	var p := prefix.strip_edges()
	var out := PackedStringArray()
	if p == "":
		return out
	for h in _names_by_hash.keys():
		if String(h).begins_with(p):
			for n in _names_by_hash[h]:
				out.append(n)
	return out

## Returns a copy of the grouping hash -> names[] (good for audits or dedup passes).
func group_by_hash() -> Dictionary:
	var out := {}
	for h in _names_by_hash.keys():
		out[h] = _names_by_hash[h].duplicate()
	return out

# --- internals ----------------------------------------------------------------

func _clear_all() -> void:
	_entries_by_name.clear()
	_textures_by_atlas.clear()
	_region_cache.clear()
	_names_by_json.clear()
	_names_by_atlas.clear()
	_names_by_page_global.clear()
	_pages_by_json.clear()
	_names_by_tag.clear()
	_name_by_id.clear()
	_names_by_hash.clear()

func _index_json(json_path: String) -> void:
	var text := FileAccess.get_file_as_string(json_path)
	if text == "":
		push_warning("AtlasRegistry: empty or unreadable JSON: %s" % json_path)
		return

	var data := JSON.parse_string(text)
	if typeof(data) != TYPE_ARRAY:
		push_warning("AtlasRegistry: top-level JSON must be an array: %s" % json_path)
		return

	var json_file := json_path.get_file()
	var json_base := json_file.get_basename()

	for item in data:
		if typeof(item) != TYPE_DICTIONARY:
			continue

		var name_key := _extract_dynamic_name_key(item)
		if name_key == "":
			push_warning("AtlasRegistry: could not find region name key in %s" % json_path)
			continue

		var rect_dict: Dictionary = item.get(name_key, {})
		var page := int(item.get("page", 0))
		var atlas_filename := String(item.get("atlas", ""))
		var metadata: Dictionary = item.get("metadata", {})
		var tags: PackedStringArray = PackedStringArray(item.get("tags", []))
		var id_str := String(item.get("id", ""))     # NEW
		var hash_str := String(item.get("hash", "")) # NEW

		if atlas_filename == "":
			push_warning("AtlasRegistry: entry '%s' missing 'atlas' in %s" % [name_key, json_path])
			continue

		var x := int(rect_dict.get("x", 0))
		var y := int(rect_dict.get("y", 0))
		var w := int(rect_dict.get("w", 0))
		var h := int(rect_dict.get("h", 0))
		var rect := Rect2i(Vector2i(x, y), Vector2i(w, h))
		var atlas_path := atlases_dir.path_join(atlas_filename)

		var entry := {
			"name": StringName(name_key),
			"rect": rect,
			"page": page,
			"atlas_filename": atlas_filename,
			"atlas_path": atlas_path,
			"json_path": json_path,
			"json_base": json_base,
			"metadata": metadata,
			"tags": tags,
			"id": id_str,       # NEW
			"hash": hash_str,   # NEW
		}

		var name_sn := StringName(name_key)
		if _entries_by_name.has(name_sn):
			push_warning("AtlasRegistry: duplicate name '%s' found. Overriding previous entry." % name_key)
		_entries_by_name[name_sn] = entry

		# secondary indexes
		_map_append_array(_names_by_json, json_base, name_key)
		_map_append_array(_names_by_atlas, atlas_filename, name_key)
		_map_append_array(_names_by_page_global, page, name_key)
		_add_page_to_json(json_base, page)
		for t in tags:
			_map_append_array(_names_by_tag, String(t), name_key)

		# NEW: id/hash
		if id_str != "":
			_name_by_id[id_str] = name_key  # last one wins, warn on collision?
		if hash_str != "":
			_map_append_array(_names_by_hash, hash_str, name_key)

func _extract_dynamic_name_key(d: Dictionary) -> String:
	for k in d.keys():
		var ks := String(k)
		if ks in _RESERVED:
			continue
		return ks
	return ""

func _add_page_to_json(json_base: String, page: int) -> void:
	var arr := _pages_by_json.get(json_base, PackedInt32Array())
	if arr.find(page) == -1:
		arr.append(page)
		_pages_by_json[json_base] = arr

func _map_append_array(map: Dictionary, key, value: String) -> void:
	var arr: PackedStringArray = map.get(key, PackedStringArray())
	arr.append(value)
	map[key] = arr

func _load_base_texture(atlas_path: String) -> Texture2D:
	if _textures_by_atlas.has(atlas_path):
		return _textures_by_atlas[atlas_path]
	if not ResourceLoader.exists(atlas_path):
		push_error("AtlasRegistry: atlas not found: %s" % atlas_path)
		return null
	var tex := ResourceLoader.load(atlas_path)
	var t2d := tex as Texture2D
	if t2d == null:
		push_error("AtlasRegistry: atlas is not a Texture2D: %s" % atlas_path)
		return null
	_textures_by_atlas[atlas_path] = t2d
	return t2d

func _build_texture_map(names: PackedStringArray) -> Dictionary:
	var out := {}
	for n in names:
		var t := get_region_texture(n)
		if t != null:
			out[n] = t
	return out

func _normalize_json_key(key_or_path: String) -> String:
	var p := key_or_path
	if p.begins_with("res://"):
		p = p.get_file()
	if p.to_lower().ends_with(".json"):
		p = p.get_basename()
	return p
