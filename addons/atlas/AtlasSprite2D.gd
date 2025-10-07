## Godot 4.4
## Sprite2D that can render a region by name OR by id (id wins if set).

class_name AtlasSprite2D
extends Sprite2D

@export var region_id: String = ""         # NEW: if provided, used first
@export var region_name: StringName
@export var warn_if_missing: bool = true
@export var auto_refresh_on_registry_rescan: bool = true

func _ready() -> void:
	_apply_region()
	if auto_refresh_on_registry_rescan and Engine.has_singleton("AtlasRegistry"):
		Atlas_Registry.scan_completed.connect(_on_registry_scan_completed)

func _apply_region() -> void:
	if not Engine.has_singleton("AtlasRegistry"):
		if warn_if_missing:
			push_warning("AtlasSprite2D: AtlasRegistry autoload not found.")
		return

	var tex: Texture2D = null
	if region_id != "":
		tex = Atlas_Registry.get_region_texture_by_id(region_id)
	if tex == null and region_name != StringName():
		tex = Atlas_Registry.get_region_texture(String(region_name))

	if tex == null:
		if warn_if_missing:
			var label := ("id=" + region_id) if region_id != "" else ("name=" + String(region_name))
			push_warning("AtlasSprite2D: region not found (" + label + ")")
		return

	texture = tex

func _on_registry_scan_completed(_count: int, _jsons: int) -> void:
	_apply_region()
