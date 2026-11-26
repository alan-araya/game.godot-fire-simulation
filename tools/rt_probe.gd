extends SceneTree
# Diz se o RenderingDevice desta máquina expõe ray tracing por hardware.
# Uso: godot --path . --script tools/rt_probe.gd

func _initialize() -> void:
	var rd := RenderingServer.get_rendering_device()
	print("RT ray_query=%s pipeline=%s device_address=%s · %s" % [
		rd.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY),
		rd.has_feature(RenderingDevice.SUPPORTS_RAYTRACING_PIPELINE),
		rd.has_feature(RenderingDevice.SUPPORTS_BUFFER_DEVICE_ADDRESS),
		rd.get_device_name()])
	quit()
