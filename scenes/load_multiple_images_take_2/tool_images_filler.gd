@tool

extends EditorScript

const IMAGES_PATH = "res://assets/balls/"
const RES_PATH = "res://Resources/images_list.tres"

func _run() -> void:
	var dir:DirAccess = DirAccess.open(IMAGES_PATH)
	var image_file_resource:ImagesListResource = ImagesListResource.new()
	
	if dir:
		var files:PackedStringArray = dir.get_files()
		for img_file_name in files:
			image_file_resource.add_file_name(IMAGES_PATH+img_file_name)
		ResourceSaver.save(image_file_resource,RES_PATH)
	pass
