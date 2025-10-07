extends ColorRect

class_name ImageWeb

@export_group("Main")
@export var url:String
@export_group("Other Stuff")
@export var img_tr:TextureRect
@export var image_download_api : ImageDownloaderAPI

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	image_download_api.req_failed.connect(_on_image_download_req_failed)
	image_download_api.res_recieved.connect(_on_image_download_req_success)
	reset_ui()
	download_image()

func _on_image_download_req_failed() -> void:
	reset_ui()
	push_warning("Could not download the image Jose")

func _on_image_download_req_success(
	result: int, response_code: int, body: PackedByteArray,image_load_method:String) -> void:
	print(image_load_method)
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		push_warning("Could not download the image Jose")
		return
	var image : Image = Image.new()
	#var error: Error = image.load_webp_from_buffer(body)
	var error: Error = FAILED
	
	if image_load_method != "":
		error = image.call(image_load_method, body)
	
	if error != OK:
		push_warning("Issue with image, dang...")
		return
	img_tr.texture = ImageTexture.create_from_image(image)
	img_tr.visible = true

func reset_ui()-> void:
	img_tr.texture = null
	img_tr.visible = false

func download_image() -> void:
	image_download_api._download(url)
