class_name CharacterView
extends SubViewportContainer
## A small 3D stage for one character: art-bible lighting (warm key, warm fill, cool rim),
## AgX tonemapping, vinyl shading, a soft contact shadow and a drag-to-spin turntable.
## Rigged characters (see CharacterRig) get full procedural life; older models fall back
## to their baked "idle"/"happy" clips.
##
##   var v := CharacterView.new("cat")      # idle
##   v.react()                              # random tap reaction, returns its name
##   v.look_at_screen(Vector2(0.4, 0.2))    # -1..1, eyes + head follow
##   v.drag(dx) / v.release()               # turntable with inertia

signal reacted(kind: String)
signal acted(action: String)

const VINYL := preload("res://assets/shaders/vinyl.gdshader")
const REACTIONS := ["giggle", "spin", "hearts", "surprised", "wave"]
const NO_OUTLINE := ["Whisker", "Spark", "Pupil", "Iris", "Mouth", "Blush", "NoseShine", "Stripe"]

var character_id := ""
var always_happy := false
var rig: CharacterRig

var _vp: SubViewport
var _turn: Node3D            # turntable yaw (player drag)
var _body: Node3D            # rig squash / hop / spin
var _shadow: MeshInstance3D
var _shadow_mat: StandardMaterial3D
var _cam: Camera3D
var _cam_base := Vector3.ZERO
var _anim: AnimationPlayer   # legacy models only
var _t := 0.0
var _yaw_vel := 0.0
var _dragging := false
var _since_drag := 10.0
var _parallax := Vector2.ZERO
var _last_reaction := ""


func _init(id := "cat", happy := false, zoom := 1.0) -> void:
	always_happy = happy
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# purely decorative: the screen around it handles touches and forwards them here
	set_process_input(false)
	set_process_unhandled_input(false)
	_vp = SubViewport.new()
	_vp.gui_disable_input = true
	_vp.handle_input_locally = false
	_vp.transparent_bg = true
	_vp.own_world_3d = true
	add_child(_vp)
	add_to_group("character_views")
	apply_quality()

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#FFE9D6")
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	# key (warm, front-left high) · fill (warm, low right) · rim (cool, behind)
	for l in [[Vector3(-42, -28, 0), 1.25, Color("#FFF1DE")], [Vector3(-8, 42, 0), 0.38, Color("#FFD9B8")],
			[Vector3(-22, 158, 0), 1.0, Color("#B8D4FF")]]:
		var d := DirectionalLight3D.new()
		d.rotation_degrees = l[0]
		d.light_energy = l[1]
		d.light_color = l[2]
		_vp.add_child(d)

	_cam = Camera3D.new()
	_cam_base = Vector3(0, 1.28, 3.65 / zoom)
	var target := Vector3(0, 1.14 if happy else 0.88, 0)
	_cam_base.y += target.y - 0.88
	_cam.transform = Transform3D(Basis.looking_at(target - _cam_base), _cam_base)
	_cam.fov = 38
	_vp.add_child(_cam)

	_turn = Node3D.new()
	_vp.add_child(_turn)
	_make_shadow()
	show_character(id)


func _make_shadow() -> void:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	grad.colors = PackedColorArray([Color(0.33, 0.18, 0.09, 0.5), Color(0.33, 0.18, 0.09, 0.22), Color(0.33, 0.18, 0.09, 0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_mat.albedo_texture = tex
	_shadow_mat.render_priority = -1
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.3, 0.95)
	_shadow = MeshInstance3D.new()
	_shadow.mesh = plane
	_shadow.material_override = _shadow_mat
	_shadow.position = Vector3(0, 0.004, 0.02)
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vp.add_child(_shadow)


# ================================================================ characters

func show_character(id: String) -> void:
	if id == character_id:
		return
	character_id = id
	for c in _turn.get_children():
		c.queue_free()
	if rig:
		rig.queue_free()
		rig = null
	_anim = null
	var scene := Characters.model(id)
	if scene == null:
		return
	_body = Node3D.new()
	_turn.add_child(_body)
	var model := scene.instantiate()
	_body.add_child(model)
	var skel := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if CharacterRig.is_compatible(skel):
		_style_vinyl(model)
		rig = CharacterRig.new()
		add_child(rig)
		rig.setup(skel, _body, Characters.profile(id))
		_sync_active()
		rig.action_started.connect(func(a): acted.emit(a))
		if always_happy:
			rig.mood = "happy"
			rig.play("celebrate", true)
	else:
		_style_legacy(model)
		_anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if _anim:
			for a in _anim.get_animation_list():
				_anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
			_anim.animation_finished.connect(func(_n): _anim.play("idle"))
			_anim.play("happy" if always_happy else "idle")


func _vinyl(src: Material, mat_name: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = VINYL
	match mat_name:
		"Eye":
			m.set_shader_parameter("use_texture", true)
			if src is BaseMaterial3D:
				m.set_shader_parameter("albedo_tex", (src as BaseMaterial3D).albedo_texture)
			m.set_shader_parameter("roughness", 0.06)
			m.set_shader_parameter("spec_strength", 0.9)
			m.set_shader_parameter("clearcoat", 2.6)
			m.set_shader_parameter("rim_strength", 0.06)
			m.set_shader_parameter("wrap", 0.2)
			m.set_shader_parameter("terminator_amount", 0.0)
		"Gloss":
			m.set_shader_parameter("roughness", 0.24)
			m.set_shader_parameter("spec_strength", 0.45)
			m.set_shader_parameter("clearcoat", 0.8)
			m.set_shader_parameter("rim_strength", 0.08)
		"Mouth":
			m.set_shader_parameter("roughness", 0.68)
			m.set_shader_parameter("spec_strength", 0.05)
			m.set_shader_parameter("clearcoat", 0.0)
			m.set_shader_parameter("rim_strength", 0.04)
		_:
			m.set_shader_parameter("roughness", 0.88)
			m.set_shader_parameter("spec_strength", 0.04)
			m.set_shader_parameter("clearcoat", 0.0)
			m.set_shader_parameter("wrap", 0.52)
			m.set_shader_parameter("terminator_amount", 0.16)
			m.set_shader_parameter("rim_strength", 0.14)
	return m


func _style_vinyl(node: Node) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			var mat_name := src.resource_name if src else "Fur"
			if src is StandardMaterial3D and (src as StandardMaterial3D).albedo_texture != null and mat_name != "Eye":
				var pbr := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
				pbr.albedo_color = Color(1.06, 1.04, 1.02)
				pbr.roughness = maxf(pbr.roughness, 0.45)
				pbr.rim_enabled = true
				pbr.rim = 0.25
				pbr.rim_tint = 0.55
				mi.set_surface_override_material(s, pbr)
			else:
				mi.set_surface_override_material(s, _vinyl(src, mat_name))
	for c in node.get_children():
		_style_vinyl(c)


## Previous-generation models (pivots + baked clips): outline + rim, as before.
func _style_legacy(node: Node) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh:
		var skip := false
		for k in NO_OUTLINE:
			if mi.name.contains(k):
				skip = true
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s) as StandardMaterial3D
			if src == null:
				continue
			var m := src.duplicate() as StandardMaterial3D
			m.rim_enabled = true
			m.rim = 0.35
			m.rim_tint = 0.6
			m.roughness = maxf(m.roughness, 0.45)
			if not skip:
				var line := StandardMaterial3D.new()
				line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				line.cull_mode = BaseMaterial3D.CULL_FRONT
				line.grow = true
				line.grow_amount = 0.016
				line.albedo_color = Color("#4d2e1e")
				m.next_pass = line
			mi.set_surface_override_material(s, m)
	for c in node.get_children():
		_style_legacy(c)


# ================================================================ public API

## One happy hop.
func cheer() -> void:
	if rig:
		rig.play("hop")
	elif _anim:
		_anim.play("happy")
		if not always_happy:
			get_tree().create_timer(_anim.get_animation("happy").length * 2.0).timeout.connect(
				func(): if _anim and not always_happy: _anim.play("idle"))


## Random tap reaction (never the same twice in a row). Returns its name.
func react() -> String:
	var weights: Dictionary = Characters.profile(character_id).get("reactions", {})
	var options := REACTIONS.filter(func(r): return r != _last_reaction)
	if not weights.is_empty():
		options = weights.keys().filter(func(r): return r != _last_reaction)
	var total := 0.0
	for r in options:
		total += float(weights.get(r, 1.0))
	var roll := randf() * total
	var kind: String = options[0]
	for r in options:
		roll -= float(weights.get(r, 1.0))
		if roll <= 0.0:
			kind = r
			break
	_last_reaction = kind
	if rig:
		rig.play({"hearts": "giggle"}.get(kind, kind))
	else:
		cheer()
	reacted.emit(kind)
	return kind


func play(action: String, loop := false) -> void:
	if rig:
		rig.play(action, loop)


func set_mood(m: String) -> void:
	if rig:
		rig.mood = m


## v in -1..1 screen space (+y up). Eyes lead, head follows, camera parallaxes slightly.
func look_at_screen(v: Vector2) -> void:
	_parallax = v
	if rig:
		rig.set_look(v)


func stop_looking() -> void:
	_parallax = Vector2.ZERO
	if rig:
		rig.clear_look()


## Camera eases in from far away (used when the level-complete card appears).
func dolly_in(seconds := 0.9) -> void:
	var near := _cam_base
	_cam_base = near + Vector3(0, 0.3, 2.4)
	_cam.position = _cam_base
	Tokens.move(create_tween().tween_property(self, "_cam_base", near, seconds))


## Where the character's feet (the model origin) appear inside this control, in pixels.
func feet_position() -> Vector2:
	if _vp.size.x <= 0:
		return Vector2(size.x / 2.0, size.y * 0.85)
	var p := _cam.unproject_position(Vector3.ZERO)
	return p * (size / Vector2(_vp.size))


func drag(dx: float) -> void:
	_dragging = true
	_since_drag = 0.0
	var d := dx * 0.012
	_turn.rotation.y += d
	_yaw_vel = lerpf(_yaw_vel, d / maxf(get_process_delta_time(), 0.001), 0.5)


func release() -> void:
	_dragging = false


## Anti-aliasing and render scale follow Tokens.tier() (called again when the tier changes).
func apply_quality() -> void:
	var t := Tokens.tier()
	_vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][t]
	_vp.scaling_3d_scale = 0.75 if t == 0 else 1.0


## A friend on a hidden screen stops animating (the container already stops rendering it).
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
		_sync_active()


func _sync_active() -> void:
	var on := is_inside_tree() and is_visible_in_tree()
	set_process(on)
	if rig:
		rig.set_process(on)
	if _anim:
		_anim.active = on


func _process(delta: float) -> void:
	_t += delta
	_since_drag += delta
	if not _dragging:
		if rig == null and _anim:
			_turn.rotation.y = lerp_angle(_turn.rotation.y, sin(_t * 0.6) * 0.35, 1.0 - exp(-2.0 * delta))
		else:
			_turn.rotation.y += _yaw_vel * delta
			_yaw_vel *= exp(-2.6 * delta)                      # inertia with damping
			if _since_drag > 1.6 and absf(_yaw_vel) < 0.6:     # drift back to face the player
				var front := roundf(_turn.rotation.y / TAU) * TAU
				_turn.rotation.y = lerpf(_turn.rotation.y, front, 1.0 - exp(-2.2 * delta))
	# contact shadow shrinks and fades as the character leaves the ground
	var h := _body.position.y if _body else 0.0
	var k := clampf(1.0 - h * 1.4, 0.35, 1.0)
	_shadow.scale = Vector3(k, 1.0, k)
	_shadow_mat.albedo_color = Color(1, 1, 1, k)
	# gentle camera parallax
	var want := _cam_base + Vector3(_parallax.x * 0.14, _parallax.y * 0.07, 0.0)
	_cam.position = _cam.position.lerp(want, 1.0 - exp(-4.0 * delta))
