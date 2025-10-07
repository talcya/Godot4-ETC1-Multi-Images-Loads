@tool
extends EditorScript

const SCAN_DIRS: Array[String] = [
	"res://assets/balls",   # add more folders if you like
]

const OUT_PATH := "res://generated/balls_manifest.gd"

func _run() -> void:
	var all_paths: Array[String] = []
	for dir_path: String in SCAN_DIRS:
		all_paths.append_array(_collect_images(dir_path))
	all_paths.sort()

	var lines: Array[String] = []
	lines.append("# Auto-generated. Do not edit.\n")
	lines.append("class_name BallsManifest")
	lines.append("extends RefCounted\n")

	lines.append("static func paths() -> Array[String]:")
	lines.append("    return [")
	for p: String in all_paths:
		lines.append("        %s," % [var_to_str(p)])
	lines.append("    ]\n")

	lines.append("static func textures() -> Array[Texture2D]:")
	lines.append("    return [")
	for p: String in all_paths:
		lines.append("        preload(%s) as Texture2D," % [var_to_str(p)])
	lines.append("    ]\n")

	if not DirAccess.dir_exists_absolute("res://generated"):
		DirAccess.make_dir_recursive_absolute("res://generated")

	var f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines))
		f.close()
		print("Wrote manifest with %d textures to: %s" % [all_paths.size(), OUT_PATH])
	else:
		push_error("Failed to write manifest: " + OUT_PATH)

func _collect_images(base: String) -> Array[String]:
	var out: Array[String] = []
	if not DirAccess.dir_exists_absolute(base):
		return out

	var stack: Array[String] = [base]
	while stack.size() > 0:
		var d: String = stack.pop_back() as String

		for sub_dir_name: String in DirAccess.get_directories_at(d):
			stack.push_back(d + "/" + sub_dir_name)

		for file_name: String in DirAccess.get_files_at(d):
			var lp: String = file_name.to_lower()
			if lp.ends_with(".png") or lp.ends_with(".webp") or lp.ends_with(".jpg"):
				out.append(d + "/" + file_name)

	return out
