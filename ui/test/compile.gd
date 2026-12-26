extends Node
## Loads every script of the module and reports the ones that fail.
func _ready() -> void:
	var bad := 0
	var todo := ["res://ui"]
	while todo.size():
		var d: String = todo.pop_back()
		for s in DirAccess.get_directories_at(d): todo.append(d + "/" + s)
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".gd"):
				var g := load(d + "/" + f) as GDScript
				if g == null or not g.can_instantiate():
					bad += 1
					print("BAD ", d, "/", f)
	print("COMPILE bad=", bad)
	get_tree().quit(bad)
