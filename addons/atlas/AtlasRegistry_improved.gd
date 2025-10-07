# Godot 4.4+
# AtlasRegistry.gd — robust, typed atlas registry that scans JSON like samplejson.json
#
# ✅ What it does
# - Scans one or more JSON files containing an Array of entries.
# - Each entry is a Dictionary shaped like this (dynamic name key highlighted):
#     {
#       "Aquanix 1": {"x":1,"y":1,"w":200,"h":200},   # <— DYNAMIC NAME KEY
#       "page": 1,
#       "atlas": "myimage_atlas.png",
#       "metadata": {"new":true,"available":true},
#       "tags": ["new","available","rare","nice"],
#       "id": "175840...b166b",
#       "hash": "a19661...13e8f021a"
#     }
# - Builds fast indexes by name, page, tag, atlas, id, and hash.
# - Lazily constructs AtlasTextures for regions (optional caching).
# - Emits signals when scanning/adding/removing.
# - Provides rich query helpers + validation + summary.
#
# 🧠 Key concept: "dynamic name key"
#   In each entry Dictionary, the region name key is the *first* key that is NOT one of:
#     ["page", "atlas", "metadata", "tags", "id", "hash"]
#   Example:
#     name = _extract_dynamic_name_key(entry)  # -> "Aquanix 1"
#
# 🔎 Inline example outputs are included in comments under each relevant function.

class_name AtlasRegistry
extends Node

signal scan_started()
signal scan_completed(total_entries: int, json_files: int)
signal entry_added(name: StringName)
signal entry_removed(name: StringName)

@export_dir var json_dir: String = "res://atlases"      # Folder to scan for .json files
@export var recursive_scan: bool = false                 # Scan subfolders too
@export var autoscan_on_ready: bool = true               # Auto-scan on _ready()
@export var cache_region_textures: bool = true           # Cache AtlasTexture per name
@export var preload_base_atlas_textures: bool = false    # Preload base textures (PNG/WEBP, etc.)
@export var verbose_logging: bool = false                 # Print details while scanning

# Reserved keys present alongside the dynamic name key inside each entry:
const RESERVED: PackedStringArray = ["page","atlas","metadata","tags","id","hash"]

# --- Data structures ---------------------------------------------------------

# Represents a single region entry
class AtlasEntry:
	var name: StringName
	var rect: Rect2i
	var page: int
	var atlas_path: String
	var metadata: Dictionary
	var tags: PackedStringArray
	var id: StringName
	var hash: StringName

	func _init(
		_name: StringName,
		_rect: Rect2i,
		_page: int,
		_atlas_path: String,
		_metadata: Dictionary,
		_tags: PackedStringArray,
		_id: StringName,
		_hash: StringName
	) -> void:
		name = _name
		rect = _rect
		page = _page
		atlas_path = _atlas_path
		metadata = _metadata
		tags = _tags
		id = _id
		hash = _hash

# --- Indexes -----------------------------------------------------------------

var _by_name: Dictionary = {}                               # name -> AtlasEntry
var _names_by_page: Dictionary = {}                         # page -> PackedStringArray
var _names_by_tag: Dictionary = {}                          # tag -> PackedStringArray
var _names_by_atlas: Dictionary = {}                        # atlas filename -> PackedStringArray
var _name_by_id: Dictionary = {}                            # id -> name (latest wins)
var _names_by_hash: Dictionary = {}                         # hash -> PackedStringArray

# Texture caches
var _base_tex_cache: Dictionary = {}                        # atlas_path -> Texture2D
var _region_tex_cache: Dictionary = {}                      # name -> Texture2D (AtlasTexture)

# --- Lifecycle ---------------------------------------------------------------

func _ready() -> void:
	if autoscan_on_ready:
		scan_dir(json_dir, recursive_scan)

# --- Public API --------------------------------------------------------------

## Scan a directory for .json files and ingest all entries.
## Example output:
##   scan_dir("res://atlases", false)
##   # prints:
##   #   [AtlasRegistry] Scanned 3 JSON files, loaded 142 entries.
func scan_dir(dir_path: String, recursive: bool=false) -> void:
	emit_signal("scan_started")
	var json_files := _collect_json_files(dir_path, recursive)
	var total := 0
	for f in json_files:
		total += ingest_json_file(f)
	if verbose_logging:
		print("[AtlasRegistry] Scanned ", json_files.size(), " JSON files, loaded ", total, " entries.")
	emit_signal("scan_completed", total, json_files.size())

## Ingest a single JSON file path. Returns number of entries loaded.
## Example output:
##   ingest_json_file("res://atlases/samplejson.json")  # -> 3
func ingest_json_file(file_path: String) -> int:
	var text := ""
	if not FileAccess.file_exists(file_path):
		_warn("JSON not found: %s" % file_path)
		return 0
	var f := FileAccess.open(file_path, FileAccess.READ)
	text = f.get_as_text()
	f.close()
	return ingest_json_text(text, file_path)

## Ingest raw JSON text (Array of Dictionaries) from any source.
## file_hint: used only for logging + atlas path resolution (siblings).
## Example output:
##   ingest_json_text("[{...},{...}]", "res://atlases/samplejson.json")  # -> 3
func ingest_json_text(json_text: String, file_hint: String="") -> int:
	var data := JSON.parse_string(json_text)
	if typeof(data) != TYPE_ARRAY:
		_warn("Top-level JSON is not an Array: %s" % file_hint)
		return 0
	var arr: Array = data
	var count := 0
	for i in arr.size():
		var entry_dict: Dictionary = arr[i]
		if typeof(entry_dict) != TYPE_DICTIONARY:
			_warn("Entry is not a Dictionary, index=%d in %s" % [i, file_hint])
			continue
		var name := _extract_dynamic_name_key(entry_dict)
		if name.is_empty():
			_warn("No dynamic name key found at index=%d in %s" % [i, file_hint])
			continue
		var rect_dict: Dictionary = entry_dict.get(name, {})
		var rect := _rect_from_dict(rect_dict)
		if rect.size == Vector2i.ZERO:
			_warn("Invalid rect for name=%s (index=%d) in %s" % [name, i, file_hint])
			continue
		var page := int(entry_dict.get("page", 0))
		var atlas_path := str(entry_dict.get("atlas", ""))
		var metadata: Dictionary = entry_dict.get("metadata", {})
		var tags: PackedStringArray = PackedStringArray(entry_dict.get("tags", []))
		var id_key := StringName(str(entry_dict.get("id","")))
		var hash_key := StringName(str(entry_dict.get("hash","")))
		var at := AtlasEntry.new(StringName(name), rect, page, atlas_path, metadata, tags, id_key, hash_key)
		add_entry(at)
		count += 1
	return count

## Add or replace one entry and update indexes/caches. Emits entry_added.
## Example output:
##   add_entry(AtlasEntry.new("Aquanix 1", Rect2i(1,1,200,200), 1, "myimage_atlas.png", {}, [], "", ""))
##   # prints:
##   #   [AtlasRegistry] Added 'Aquanix 1' (page 1, atlas myimage_atlas.png).
func add_entry(e: AtlasEntry) -> void:
	# Replace existing with same name (common practical behavior)
	if _by_name.has(e.name):
		remove_entry(e.name)
	_by_name[e.name] = e

	# Index: page
	if not _names_by_page.has(e.page):
		_names_by_page[e.page] = PackedStringArray()
	var by_page: PackedStringArray = _names_by_page[e.page]
	if not by_page.has(str(e.name)):
		by_page.append(str(e.name))

	# Index: tags
	for t in e.tags:
		if not _names_by_tag.has(t):
			_names_by_tag[t] = PackedStringArray()
		var by_tag: PackedStringArray = _names_by_tag[t]
		if not by_tag.has(str(e.name)):
			by_tag.append(str(e.name))

	# Index: atlas filename (not full path to be resilient to moves)
	var atlas_file := _basename(e.atlas_path)
	if not _names_by_atlas.has(atlas_file):
		_names_by_atlas[atlas_file] = PackedStringArray()
	var by_atlas: PackedStringArray = _names_by_atlas[atlas_file]
	if not by_atlas.has(str(e.name)):
		by_atlas.append(str(e.name))

	# Index: id
	if not String(e.id).is_empty():
		_name_by_id[e.id] = e.name  # latest wins

	# Index: hash
	if not _names_by_hash.has(e.hash):
		_names_by_hash[e.hash] = PackedStringArray()
	var by_hash: PackedStringArray = _names_by_hash[e.hash]
	if not by_hash.has(str(e.name)):
		by_hash.append(str(e.name))

	# Optional: preload base textures for faster first region creation
	if preload_base_atlas_textures and not _base_tex_cache.has(e.atlas_path):
		var base := _load_base_texture(e.atlas_path)
		if base:
			_base_tex_cache[e.atlas_path] = base

	if verbose_logging:
		print("[AtlasRegistry] Added '", e.name, "' (page ", e.page, ", atlas ", e.atlas_path, ").")
	emit_signal("entry_added", e.name)

## Remove an entry by name. Clears region cache for that name. Emits entry_removed.
## Example output:
##   remove_entry(&"Aquanix 1")
##   # prints:
##   #   [AtlasRegistry] Removed 'Aquanix 1'.
func remove_entry(name: StringName) -> void:
	if not _by_name.has(name):
		return
	var e: AtlasEntry = _by_name[name]
	_by_name.erase(name)

	# Remove from page index
	if _names_by_page.has(e.page):
		var a: PackedStringArray = _names_by_page[e.page]
		a.remove_at(a.find(str(name)))
		if a.is_empty():
			_names_by_page.erase(e.page)

	# Remove from tags index
	for t in e.tags:
		if _names_by_tag.has(t):
			var b: PackedStringArray = _names_by_tag[t]
			b.remove_at(b.find(str(name)))
			if b.is_empty():
				_names_by_tag.erase(t)

	# Remove from atlas index
	var atlas_file := _basename(e.atlas_path)
	if _names_by_atlas.has(atlas_file):
		var c: PackedStringArray = _names_by_atlas[atlas_file]
		c.remove_at(c.find(str(name)))
		if c.is_empty():
			_names_by_atlas.erase(atlas_file)

	# Remove from id index (if points to this name)
	for k in _name_by_id.keys():
		if _name_by_id[k] == name:
			_name_by_id.erase(k)
			break

	# Remove from hash index
	if _names_by_hash.has(e.hash):
		var d: PackedStringArray = _names_by_hash[e.hash]
		var idx := d.find(str(name))
		if idx != -1:
			d.remove_at(idx)
		if d.is_empty():
			_names_by_hash.erase(e.hash)

	# Region texture cache for this name
	_region_tex_cache.erase(name)

	if verbose_logging:
		print("[AtlasRegistry] Removed '", name, "'.")
	emit_signal("entry_removed", name)

# --- Queries -----------------------------------------------------------------

## Get all names (sorted).
## Example output:
##   get_names()  # -> PackedStringArray(["Aquanix 1","Bronx 2", ...])
func get_names() -> PackedStringArray:
	var out := PackedStringArray()
	for k in _by_name.keys():
		out.append(str(k))
	out.sort()
	return out

## Check if a name exists.
## Example output:
##   has_name(&"Aquanix 1")  # -> true
func has_name(name: StringName) -> bool:
	return _by_name.has(name)

## Get AtlasEntry for a name, or null if missing.
## Example output:
##   var e := get_entry(&"Aquanix 1")
##   # e.rect == Rect2i(1,1,200,200), e.page == 1, e.atlas_path == "myimage_atlas.png"
func get_entry(name: StringName) -> AtlasEntry:
	return _by_name.get(name, null)

## Find names by tag.
## Example output:
##   find_by_tag("new")  # -> PackedStringArray(["Aquanix 1"])
func find_by_tag(tag: String) -> PackedStringArray:
	return _names_by_tag.get(tag, PackedStringArray())

## Find names by page number.
## Example output:
##   find_by_page(3)  # -> PackedStringArray(["Bronx 2"])
func find_by_page(page: int) -> PackedStringArray:
	return _names_by_page.get(page, PackedStringArray())

## Find names by atlas filename (not full path), e.g. "myimage_atlas2.png".
## Example output:
##   find_by_atlas("myimage_atlas2.png")  # -> PackedStringArray(["Bronx 2"])
func find_by_atlas(atlas_file: String) -> PackedStringArray:
	return _names_by_atlas.get(atlas_file, PackedStringArray())

## Resolve a name from an id (if present).
## Example output:
##   name_from_id(&"175840...269d")  # -> "Bronx 2" (or empty StringName if unknown)
func name_from_id(id_key: StringName) -> StringName:
	return _name_by_id.get(id_key, StringName())

## Names sharing a hash.
## Example output:
##   names_from_hash(&"a19661...021b")  # -> PackedStringArray(["Bronx 2","Bronx 2"])
func names_from_hash(hash_key: StringName) -> PackedStringArray:
	return _names_by_hash.get(hash_key, PackedStringArray())

## Get a set of all unique tags.
## Example output:
##   get_unique_tags()  # -> PackedStringArray(["available","new","nice","rare","unique"])
func get_unique_tags() -> PackedStringArray:
	var tags := PackedStringArray()
	for k in _names_by_tag.keys():
		tags.append(k)
	tags.sort()
	return tags

## Build (or fetch from cache) an AtlasTexture for a region name.
## Example output:
##   var tex := get_region_texture(&"Aquanix 1")
##   # tex is a Texture2D you can assign to a Sprite2D.texture
func get_region_texture(name: StringName) -> Texture2D:
	if cache_region_textures and _region_tex_cache.has(name):
		return _region_tex_cache[name]

	var e: AtlasEntry = _by_name.get(name, null)
	if e == null:
		return null

	var base := _base_tex_cache.get(e.atlas_path, null)
	if base == null:
		base = _load_base_texture(e.atlas_path)
		if base == null:
			_warn("Base atlas texture not found: %s for name=%s" % [e.atlas_path, name])
			return null
		_base_tex_cache[e.atlas_path] = base

	var atlas_tex := AtlasTexture.new()
	atlas_tex.atlas = base
	atlas_tex.region = Rect2(e.rect.position, e.rect.size)

	if cache_region_textures:
		_region_tex_cache[name] = atlas_tex
	return atlas_tex

## Preload region textures for a list of names. Returns number actually built.
## Example output:
##   preload_regions(PackedStringArray(["Aquanix 1","Bronx 2"]))  # -> 2
func preload_regions(names: PackedStringArray) -> int:
	var n := 0
	for nm in names:
		if get_region_texture(StringName(nm)) != null:
			n += 1
	return n

## Clear all caches (base + region textures).
## Example output:
##   clear_caches()  # -> (prints nothing, but frees memory references)
func clear_caches() -> void:
	_base_tex_cache.clear()
	_region_tex_cache.clear()

## Human-friendly summary.
## Example output:
##   print(summary())
##   # {"names": 3, "pages": 3, "atlases": 3, "tags": 5, "ids": 3, "hashes": 3}
func summary() -> Dictionary:
	return {
		"names": _by_name.size(),
		"pages": _names_by_page.size(),
		"atlases": _names_by_atlas.size(),
		"tags": _names_by_tag.size(),
		"ids": _name_by_id.size(),
		"hashes": _names_by_hash.size(),
	}

# --- Helpers -----------------------------------------------------------------

## Extract the dynamic region name key from a JSON entry Dictionary.
## Example output:
##   _extract_dynamic_name_key({"Aquanix 1":{"x":1,"y":1,"w":200,"h":200}, "page":1})
##   # -> "Aquanix 1"
func _extract_dynamic_name_key(d: Dictionary) -> String:
	for k in d.keys():
		if not RESERVED.has(str(k)):
			# Return first non-reserved key
			return str(k)
	return ""

## Convert {"x":..,"y":..,"w":..,"h":..} to Rect2i
## Example output:
##   _rect_from_dict({"x":1,"y":1,"w":200,"h":200})
##   # -> Rect2i(1,1,200,200)
func _rect_from_dict(dd: Dictionary) -> Rect2i:
	if dd.is_empty():
		return Rect2i()
	var x := int(dd.get("x", 0))
	var y := int(dd.get("y", 0))
	var w := int(dd.get("w", 0))
	var h := int(dd.get("h", 0))
	if w <= 0 or h <= 0:
		return Rect2i()
	return Rect2i(x, y, w, h)

## Load a base atlas image (PNG/WEBP/etc.) using project path rules.
## Example output:
##   _load_base_texture("res://atlases/myimage_atlas.png")  # -> Texture2D or null
func _load_base_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	# If the JSON was near the atlas, keep relative paths as-is.
	# For external absolute paths, ResourceLoader can still load if import exists.
	var tex := ResourceLoader.load(path)
	if tex == null:
		# Try resolving filename-only via res:// atlases dir
		var try_path := json_dir.path_join(_basename(path))
		tex = ResourceLoader.load(try_path)
	return tex

## Collect .json files under a folder.
## Example output:
##   _collect_json_files("res://atlases", false)
##   # -> PackedStringArray(["res://atlases/a.json","res://atlases/b.json"])
func _collect_json_files(dir_path: String, recursive: bool) -> PackedStringArray:
	var results := PackedStringArray()
	if not DirAccess.dir_exists_absolute(dir_path):
		_warn("Directory not found: %s" % dir_path)
		return results

	var d := DirAccess.open(dir_path)
	if d == null:
		_warn("Failed to open dir: %s" % dir_path)
		return results

	d.list_dir_begin()
	while true:
		var fn := d.get_next()
		if fn.is_empty():
			break
		if d.current_is_dir():
			if recursive and fn != "." and fn != "..":
				var sub := dir_path.path_join(fn)
				for p in _collect_json_files(sub, true):
					results.append(p)
		else:
			if fn.to_lower().ends_with(".json"):
				results.append(dir_path.path_join(fn))
	d.list_dir_end()
	results.sort()
	return results

## Just the filename part of a path.
## Example output:
##   _basename("res://atlases/myimage_atlas.png")  # -> "myimage_atlas.png"
func _basename(p: String) -> String:
	var s := p.rsplit("/", false, 1)
	return s[1] if s.size() > 1 else p

func _warn(msg: String) -> void:
	if verbose_logging:
		push_warning("[AtlasRegistry] " + msg)


# ------------------------------
# QUICK-START (how to use)
# ------------------------------
# 1) Add this script as an autoload or a node in your scene:
#    - Project Settings -> AutoLoad -> Path: res://AtlasRegistry.gd, Node Name: AtlasRegistry (Enable)
#    - OR drop it into your main scene as a child node.
# 2) Put your JSON files in `json_dir` (default: res://atlases).
# 3) Ensure the "atlas" paths in JSON are valid project resources (e.g., res://atlases/foo.webp).
# 4) Call `scan_dir(json_dir)` or let autoscan run on _ready().
#
# Example (from any script):
#   AtlasRegistry.scan_dir("res://atlases", true)  # recursive
#   print(AtlasRegistry.summary())
#   var names := AtlasRegistry.get_names()
#   var tex := AtlasRegistry.get_region_texture(&"Aquanix 1")  # use in Sprite2D.texture
#
# Example outputs after scanning samplejson.json:
#   AtlasRegistry.get_names()
#   # -> PackedStringArray(["Aquanix 1", "Bronx 2", "Bronx 2"])
#   AtlasRegistry.find_by_page(3)
#   # -> PackedStringArray(["Bronx 2"])
#   AtlasRegistry.find_by_atlas("myimage_atlas2.png")
#   # -> PackedStringArray(["Bronx 2"])
#   AtlasRegistry.get_unique_tags()
#   # -> PackedStringArray(["available","new","nice","rare","unique"])
#   AtlasRegistry.name_from_id(&"1758405276183-6dc60d39a2f14fea811ba11d932b269d")
#   # -> "Bronx 2"
