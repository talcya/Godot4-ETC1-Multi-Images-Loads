extends Node2D

@onready var sprite_2d: Sprite2D = $Sprite2D

var image_folder_path = "res://assets/balls/"
var image_list : Array = []
var current_index:int = 0

const supported_image_formats = [
	"png",     # Portable Network Graphics
	"jpg",     # JPEG Image
	"jpeg",    # JPEG Image
	"bmp",     # Bitmap Image File
	"gif",     # Graphics Interchange Format
	"tga",     # Targa Image File
	"webp",    # WebP Image Format
	"svg",     # Scalable Vector Graphics
	"hdr",     # High Dynamic Range Image
	"exr",     # OpenEXR Image Format
	"ico",     # Icon File Format
	"tiff",    # Tagged Image File Format
]
# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	load_images_from_folder(image_folder_path)
	load_image_from_index(current_index)
	#sprite_2d.texture = image_list[current_index]
	pass # Replace with function body.


#func walk_directory(path):
	#var dir = DirAccess.open(path)
	#if dir:
		#dir.list_dir_begin()
		#var file_name = dir.get_next()
		#
		#while file_name != "":
			#if file_name.begins_with("."):  # Skip hidden files/folders if needed
				#file_name = dir.get_next()
				#continue
#
			##var full_path = path.plus_file(file_name)
			#var full_path = path+file_name
			#
			#if dir.current_is_dir():
				#print("Found directory: " + full_path)
				## Recursively process subdirectory
				#walk_directory(full_path + "/")
			#else:
				#print("Found file: " + full_path)
				#if image_extension_validator(full_path):
					#call_deferred("add_image_to_sprite2d", full_path)
			#
			#file_name = dir.get_next()
		#dir.list_dir_end()
	#else:
		#print("An error occurred when trying to access the path: " + path)

func walk_directory(path: String) -> Array:
	var results: Array = []
	var dir := DirAccess.open(path)
	if dir == null:
		push_error("Could not open: %s" % path)
		return results

	dir.list_dir_begin()  # ✅ FIXED
	var name := dir.get_next()
	while name != "":
		var full := path.path_join(name)
		if dir.current_is_dir():
			results.append_array(walk_directory(full))
		else:
			if image_extension_validator(name):
				results.append(full)
				image_list.append(load(full))
		name = dir.get_next()
	dir.list_dir_end()
	return results

func image_extension_validator(img_string:String)->bool:
	var image_name_split = img_string.split(".")
	if image_name_split[-1] in supported_image_formats:
		return true
	return false

func add_image_to_sprite2d(img_location:String)->void:
	print(img_location)
	print(image_extension_validator(img_location))
	sprite_2d.texture = load(img_location)

func load_images_from_folder(folder_path: String):
	var dir = DirAccess.open(folder_path)
	var files = walk_directory(image_folder_path)

func load_image_from_index(idx:int)->void:
	sprite_2d.texture = image_list[idx]

func scroll_images()->void:
	if current_index >= image_list.size():
		current_index = 0
	elif current_index < 0:
		current_index = image_list.size() - 1
	load_image_from_index(current_index)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	if Input.is_action_just_pressed("left"):
		print("left, Current Index -> ",str(current_index))
		current_index -= 1
		scroll_images()
	elif Input.is_action_just_pressed("right"):
		print("right, Current Index -> ",str(current_index))
		current_index += 1
		scroll_images()
