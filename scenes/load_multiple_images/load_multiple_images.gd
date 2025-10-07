extends Control

#const BallsManifest := preload("res://generated/balls_manifest.gd")
const BallsManifestScript := preload("res://generated/balls_manifest.gd")

var image_folder_path = "res://assets/balls/"
@onready var grid_container: GridContainer = $GridContainer

# variables for pagination
var images_list:Array=[]
var texture_rects:Array=[]
var current_page_index:int=0
var images_per_page:int=9
var total_pages:int=0

#variables for transition effects
var fade_duration:float=0.5
var fade_timer:float=0.0
var transition_alpha:float=1.0
var is_fading:bool = false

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

# Either rely on class_name (after the builder ran once):
func get_all_ball_paths() -> Array[String]:
	return BallsManifest.paths()

#func get_all_ball_textures() -> Array[Texture2D]:
	#return BallsManifest.textures()

# Or preload explicitly (both work):
#
func get_all_ball_textures() -> Array[Texture2D]:
	return BallsManifestScript.textures()

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	get_all_ball_textures()
	walkthrough_dirs(image_folder_path)
	total_pages = ceil(images_list.size() / float(images_per_page))
	set_texture_rect_for_page()
	page(0)
	Utilz.pprint(("Total Pages: "+str(total_pages)))
	print("Total Images Per Pages: ",images_per_page)
	print("Images Aray Size: ",images_list.size())
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	if is_fading:
		fade_timer += delta
		transition_alpha = clamp(fade_timer / fade_duration, 0.0, 1.0)
	
	# Apply fade effect to the TextureRects
	for rect in texture_rects:
		rect.modulate = Color(1, 1, 1, transition_alpha)
	
	if fade_timer >= fade_duration:
		is_fading = false
		fade_timer = 0.0
		transition_alpha = 1.0

	change_page_number()

func change_page_number()->void:
	if Input.is_action_just_pressed("left"):
		print("Left Pressed")
		current_page_index -=1
		if current_page_index < 0:
			current_page_index = total_pages -1
		page(current_page_index)
		print("Current Page Index:", current_page_index)
	if Input.is_action_just_pressed("right"):
		print("Right Pressed")
		current_page_index +=1
		if current_page_index > total_pages:
			current_page_index = 0
		call_deferred("page",current_page_index)
		print("Current Page Index:", current_page_index)

func image_extension_validator(img_string:String)->bool:
	var image_name_split = img_string.split(".")
	if image_name_split[-1] in supported_image_formats:
		return true
	return false

func walkthrough_dirs(path:String)->void:
	var dir := DirAccess.open(path)
	
	dir.list_dir_begin()
	var file_name = dir.get_next()
	
	while file_name != "":
		if file_name.begins_with("."):
			push_warning("cant process hidden files")
			file_name = dir.get_next()
			continue
		var full_path = path.path_join(file_name)
		if dir.current_is_dir():
			walkthrough_dirs(full_path)
		if image_extension_validator(full_path):
			images_list.append(full_path)
		file_name = dir.get_next()
	dir.list_dir_end()

func load_images_from_directory(directory_path: String) -> Array[ImageTexture]:
	var textures = []
	var dir = DirAccess.open(directory_path)
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		while file_name != "":
			if not dir.current_is_dir() and file_name.ends_with(".png"):
				var full_path = directory_path.path_join(file_name)
				# ResourceLoader understands the exported resource paths.
				var image_texture = ResourceLoader.load(full_path)
				if image_texture:
					textures.append(image_texture)
			file_name = dir.get_next()
	print("________________________________________")
	print(textures[0])
	print(typeof(textures[0]))
	return textures

# Set texture for images on current page
func set_texture_rect_for_page() -> void:
	for i in range(images_per_page):
		var rect = TextureRect.new()
		rect.custom_minimum_size = Vector2(300,300)
		rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		rect.visible = false
		texture_rects.append(rect)
		grid_container.add_child(rect)

# Show images for a given page
func page(page_index:int)-> void:
	var start_index = page_index * images_per_page
	var end_index = min (start_index + images_per_page, images_list.size())
	print("INDEXES ::: ", start_index," - ", end_index)
	for i in range(images_per_page):
		if start_index + i < end_index:
			print(i)
			var rect = texture_rects[i]
			rect.texture = ResourceLoader.load(images_list[start_index+i])
			rect.visible = true
		else:
			texture_rects[i].visible = false # Hide any unused rects
	start_fade_transition()
	pass
# Handle the fade transition
func start_fade_transition():
	is_fading = true
	fade_timer = 0.0
	transition_alpha = 0.0
