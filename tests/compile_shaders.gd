# Compiles every .gdshader in res:// using Godot 4.8's shader compiler.
# Run: Godot --headless --path . --script res://tests/compile_shaders.gd
extends SceneTree


func _initialize() -> void:
	var paths: PackedStringArray = _find("res://", "gdshader")
	for path: String in paths:
		print("compiling ", path)
		var shader: Shader = load(path) as Shader
		if shader == null:
			push_error("Failed to load shader: %s" % path)
			quit(1)
			return
		shader.get_shader_uniform_list()
	print("Compiled %d shaders" % paths.size())
	quit(0 if paths.size() >= 4 else 1)


func _find(dir: String, ext: String) -> PackedStringArray:
	var found := PackedStringArray()
	for file: String in DirAccess.get_files_at(dir):
		if file.get_extension() == ext:
			found.append(dir.path_join(file))
	for sub: String in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			found.append_array(_find(dir.path_join(sub), ext))
	return found
