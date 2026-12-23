@tool
extends EditorPlugin
## AnyFire works without enabling anything: the classes are global and the server creates itself.
## Enabling the plugin only adds the version check below.


func _enter_tree() -> void:
	if RenderingServer.get_rendering_device() == null:
		push_warning("AnyFire: the simulation needs the Forward+ or Mobile renderer. With Compatibility, fires fall back to a procedural flame.")
