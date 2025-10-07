extends Resource

class_name ImagesListResource

@export var images_names:Array[String]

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

func image_extension_validator(img_string:String)->bool:
	var image_name_split = img_string.split(".")
	if image_name_split[-1] in supported_image_formats:
		return true
	return false

func add_file_name(file_name:String) ->void:
	if image_extension_validator(file_name):
		images_names.append(file_name)
