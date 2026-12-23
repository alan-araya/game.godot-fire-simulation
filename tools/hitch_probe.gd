extends SceneTree
# Conta quadros longos (> 50 ms) numa cena vazia: separa travadas do sistema das do projeto.
#   godot --path . --screen N --script tools/hitch_probe.gd -- [--s=20] [--vsync=0..3] [--fps=240] [--carga=N] [--modo=0|3|4]
# --carga=N gasta GPU com N retangulos de tela cheia, para ver se a travada depende do uso da placa.
var _clock := 0.0
var _hitches := 0
var _limit := 7.0
var _frames := 0
var _t0 := 0
var _last := 0
var _lost := 0.0
var _mode := -1


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_limit = float(args.get("s", "7"))
	if args.has("vsync"):
		DisplayServer.window_set_vsync_mode(int(args.vsync))
	_mode = int(args.get("modo", "-1"))      # 0 janela, 3 tela cheia, 4 exclusiva
	if args.has("fps"):
		Engine.max_fps = int(args.fps)
	var cam := Camera3D.new()
	root.add_child(cam)
	for i in int(args.get("carga", "0")):
		var m := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(20, 12)
		m.mesh = q
		m.position.z = -4.0 - i * 0.01
		var sm := ShaderMaterial.new()
		sm.shader = Shader.new()
		sm.shader.code = "shader_type spatial; render_mode unshaded, blend_add, depth_test_disabled; void fragment(){ float s=0.0; for(int i=0;i<60;i++){ s+=sin(UV.x*float(i)+TIME)*cos(UV.y*float(i)); } ALBEDO=vec3(s*0.0001); ALPHA=0.1; }"
		m.material_override = sm
		root.add_child(m)
	_t0 = Time.get_ticks_msec()
	_last = Time.get_ticks_usec()


func _process(delta: float) -> bool:
	_clock += delta
	_frames += 1
	if _mode >= 0 and _frames == 3:
		root.mode = _mode as Window.Mode
	# o Godot limita o delta a ~140 ms: o tempo de verdade vem do relogio
	var now := Time.get_ticks_usec()
	var real := (now - _last) / 1000.0
	_last = now
	if real > 50.0 and _clock > 0.5:
		_hitches += 1
		_lost += real
		print("HITCH t=%.2f %.0f ms (delta %.0f)" % [_clock, real, delta * 1000.0])
	if _clock > _limit:
		print("PROBE travadas=%d (%.1f s parado) em %.0f s · %.0f fps · vsync=%d max_fps=%d · %s · %s · tela %d de %d (%s, %.0f Hz) modo %d" % [_hitches, _lost / 1000.0, (Time.get_ticks_msec() - _t0) / 1000.0, _frames / _clock,
			DisplayServer.window_get_vsync_mode(), Engine.max_fps, RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_name(),
			root.current_screen, DisplayServer.get_screen_count(), DisplayServer.screen_get_size(root.current_screen), DisplayServer.screen_get_refresh_rate(root.current_screen), root.mode])
		return true
	return false
