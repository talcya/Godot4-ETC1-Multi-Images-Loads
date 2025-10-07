extends Control


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	print(". . . . . . . . . . . . . . . . . . . . . ")
	AtlasRegistryImproved.scan_started.connect(func(): print("Scan started"))
	AtlasRegistryImproved.scan_completed.connect(func(total: int, files: int):
		print("Scan done: %d entries from %d files" % [total, files]))
	print(AtlasRegistryImproved._names_by_atlas)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
