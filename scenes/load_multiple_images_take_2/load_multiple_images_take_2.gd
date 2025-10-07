extends Control

@onready var grid_container: GridContainer = $GridContainer

var images_files_loaded:Array[Texture2D]
var page_number:int = 0
var images_per_page:int = 9
var total_pages:int=0


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	total_pages = ceil(images_files_loaded.size() / float(images_per_page))
	print("Images Aray Size: ",images_files_loaded.size())
	print("Total Images Per Pages: ",images_per_page)
	print("Total Pages: ",total_pages)

	pass # Replace with function body.

func _enter_tree() -> void:
	var images_resource:ImagesListResource = load("res://Resources/images_list.tres")
	for file_name in images_resource.images_names:
		images_files_loaded.append(load(file_name))
	_shuffle_images()
	print(get_image(0).resource_path)

func _shuffle_images() ->void:
	images_files_loaded.shuffle()

func get_image(indx:int) -> Texture2D:
	return images_files_loaded[indx]

func get_random_image()-> Texture2D:
	return images_files_loaded.pick_random()

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
