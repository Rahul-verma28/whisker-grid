class_name CharacterRig
extends Node
## Procedural animation for any character GLB whose Skeleton3D uses the shared bone names
## (root, hips, spine, head, ear_L/R, eye_L/R, lid_up_L/R, lid_lo_L/R, arm_L/R, tail_1..4)
## and mouth meshes named Mouth_cat / Mouth_smile / Mouth_open / Mouth_sad.
##
## Layers, every frame:
##   idle life  -> breathing, random (double) blinks, idle sway, idle variants (yawn, ear twitch...)
##   look-at    -> eyes lead, head follows, both damped and clamped
##   secondary  -> ears and tail on damped springs, lagging behind head motion
##   actions    -> hop / spin / giggle / surprised / wave / celebrate / sad / sleep / yawn
##                 (anticipation -> action -> overshoot -> settle, volume-preserving squash)
##   mood       -> lids + mouth (idle, happy, sad, surprised, sleep, effort)
## Personality comes from Characters.PROFILES (tempo, bounce, blink rate, resting lids...).

signal action_finished(name: String)
signal action_started(name: String)

var skel: Skeleton3D
var body_root: Node3D          # node we squash, stretch, hop and spin (feet at origin)
var profile: Dictionary = {}
var mood := "idle"
var look_target := Vector2.ZERO    # -1..1 in screen space (+x right, +y up)
var has_look := false

var _b := {}                 # bone name -> index
var _rest := {}              # index -> rest local rotation
var _gq := {}                # index -> global rest rotation (model space)
var _mouths := {}
var _bs_mesh: MeshInstance3D
var _bs_idx := {}            # blend shape name -> index (Smile, Open, Blink, Sad)
var _bs_val := {}            # smoothed current weight
var _t := 0.0
var _look := Vector2.ZERO
var _look_v := Vector2.ZERO
var _prev_head_yaw := 0.0
var _ears := []              # [Spring flap, Spring tilt] per ear
var _tail := []              # Spring per segment (follow-through)
var _lid_up := Spring.new(900.0, 48.0, 0.25)
var _lid_lo := Spring.new(900.0, 48.0, 0.0)
var _blink_in := 2.0
var _blink := 0.0            # 0..1 overlay closure
var _blink_queue := 0
var _idle_in := 6.0
var _auto_look := Vector2.ZERO
var _action := ""
var _at := 0.0               # action time
var _dur := 0.0
var _loop := false
var _sleep_idle := 0.0


func setup(skeleton: Skeleton3D, root: Node3D, prof: Dictionary) -> void:
	skel = skeleton
	body_root = root
	profile = prof
	for i in skel.get_bone_count():
		_b[skel.get_bone_name(i)] = i
		_rest[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
		_gq[i] = skel.get_bone_global_rest(i).basis.get_rotation_quaternion()
	for n in root.find_children("Mouth_*", "MeshInstance3D", true, false):
		_mouths[n.name] = n
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi and mi.get_blend_shape_count() > 0:
			_bs_mesh = mi
			for k in mi.get_blend_shape_count():
				var nm := String(mi.mesh.get_blend_shape_name(k)) if mi.mesh else ""
				if nm != "":
					_bs_idx[nm] = k
					_bs_val[nm] = 0.0
			break
	for i in 2:
		_ears.append([Spring.new(260.0, 9.0), Spring.new(260.0, 11.0)])
	for i in 4:
		_tail.append(Spring.new(90.0 - i * 12.0, 7.0))
	_lid_up.value = float(profile.get("lid", 0.2))
	_blink_in = randf_range(1.0, 3.0)
	set_process(true)


static func is_compatible(skeleton: Skeleton3D) -> bool:
	return skeleton != null and skeleton.find_bone("head") >= 0 and skeleton.find_bone("lid_up_L") >= 0


# ================================================================ public API

func play(action: String, loop := false, from_player := true) -> void:
	_action = action
	_at = 0.0
	_loop = loop
	_dur = {"hop": 0.8, "spin": 1.0, "giggle": 1.1, "surprised": 0.9, "wave": 1.5, "celebrate": 1.3,
		"sad": 1.6, "yawn": 1.7, "tail_flick": 0.9, "ear_twitch": 0.5, "look_around": 2.4, "nod": 0.6}.get(action, 1.0)
	action_started.emit(action)
	if from_player:
		_sleep_idle = 0.0
	if action in ["surprised", "hop", "spin", "celebrate"]:
		for e in _ears:
			e[1].kick(-6.0)          # ears perk up
	if mood == "sleep":
		mood = "idle"


func stop_action() -> void:
	_action = ""
	_loop = false


func set_look(v: Vector2) -> void:
	look_target = v.clamp(Vector2(-1, -1), Vector2(1, 1))
	has_look = true
	_sleep_idle = 0.0


func clear_look() -> void:
	has_look = false


func blend_value(bs_name: String) -> float:
	if _bs_mesh == null or not _bs_idx.has(bs_name):
		return 0.0
	return _bs_mesh.get_blend_shape_value(int(_bs_idx[bs_name]))


# ================================================================ frame

func _process(delta: float) -> void:
	if skel == null:
		return
	var tempo: float = profile.get("tempo", 1.0)
	_t += delta * tempo
	_sleep_idle += delta
	_update_action(delta)
	_update_idle(delta)
	_apply(delta, tempo)


func _update_action(delta: float) -> void:
	if _action == "":
		return
	_at += delta
	if _at >= _dur:
		if _loop:
			_at = fmod(_at, _dur)
		else:
			var done := _action
			_action = ""
			action_finished.emit(done)


func _update_idle(delta: float) -> void:
	# random blinks, sometimes doubled
	_blink_in -= delta
	if _blink_in <= 0.0:
		var range_: Array = profile.get("blink", [2.0, 6.0])
		if _blink_queue > 0:
			_blink_queue -= 1
			_blink_in = 0.18
		else:
			_blink_in = randf_range(range_[0], range_[1])
			if randf() < float(profile.get("double_blink", 0.2)):
				_blink_queue = 1
		_blink = 1.0
	_blink = maxf(0.0, _blink - delta * 7.5)
	# idle variants while nothing else is happening
	if _action == "" and mood == "idle":
		_idle_in -= delta
		if _idle_in <= 0.0:
			_idle_in = randf_range(5.0, 11.0)
			play(_pick_variant(), false, false)
	if not has_look and _action == "":
		if randf() < delta * 0.35:
			_auto_look = Vector2(randf_range(-0.7, 0.7), randf_range(-0.3, 0.4))


func _pick_variant() -> String:
	var w: Dictionary = profile.get("variants", {"look_around": 1})
	var total := 0.0
	for k in w:
		total += float(w[k])
	var r := randf() * total
	for k in w:
		r -= float(w[k])
		if r <= 0.0:
			return k
	return "look_around"


# ---------------------------------------------------------------- pose helpers
var _pose := {}   # index -> accumulated model-space quaternion this frame


func _rot(bone: String, axis: Vector3, angle: float) -> void:
	var i: int = _b.get(bone, -1)
	if i < 0 or is_zero_approx(angle):
		return
	var q := Quaternion(axis.normalized(), angle)
	_pose[i] = q * _pose.get(i, Quaternion.IDENTITY)


func _commit() -> void:
	for i in _rest:
		var g: Quaternion = _gq[i]
		var delta_q: Quaternion = _pose.get(i, Quaternion.IDENTITY)
		var local := g.inverse() * delta_q * g          # model-space rotation -> bone space
		skel.set_bone_pose_rotation(i, _rest[i] * local)
	_pose.clear()


static func _ss(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Anticipation -> launch -> air -> land -> settle for a hop. Returns [height, squash].
static func _hop_curve(p: float, amp: float) -> Array:
	var h := 0.0
	var s := 1.0
	if p < 0.2:                                   # anticipation crouch
		s = 1.0 - 0.18 * _ss(0.0, 0.2, p) * amp
	elif p < 0.62:                                # launch + airborne arc
		var a := (p - 0.2) / 0.42
		h = sin(a * PI) * 0.42 * amp
		s = 1.0 + 0.16 * amp * (1.0 - a) * _ss(0.2, 0.28, p)
	elif p < 0.74:                                # landing squash
		s = 1.0 - 0.15 * amp * sin((p - 0.62) / 0.12 * PI)
	else:                                         # settle with a little overshoot
		s = 1.0 + 0.04 * amp * sin((p - 0.74) / 0.26 * TAU) * (1.0 - (p - 0.74) / 0.26)
	return [h, s]


# ---------------------------------------------------------------- the pose
func _apply(delta: float, tempo: float) -> void:
	var bounce: float = profile.get("bounce", 1.0)
	var t := _t
	var p := _at / maxf(_dur, 0.001)
	var hop_h := 0.0
	var squash := 1.0
	var spin := 0.0
	var head_pitch := 0.0
	var head_roll := sin(t * 0.7) * 0.035 + float(profile.get("tilt", 0.05)) * sin(t * 0.23)
	var head_yaw := 0.0
	var arm_l := 0.0
	var arm_r := 0.0
	var arm_r_fwd := 0.0
	var tail_boost := 0.0
	var want_mood := mood
	var lid_up: float = profile.get("lid", 0.2)
	var lid_lo := 0.0

	# ----- falling asleep when ignored
	if mood == "idle" and _sleep_idle > 20.0 and _action == "":
		want_mood = "sleep"

	# ----- actions
	match _action:
		"hop", "celebrate":
			var c := _hop_curve(p, bounce)
			hop_h = c[0]
			squash = c[1]
			want_mood = "happy"
			if _action == "celebrate":
				arm_r = -0.38 * _ss(0.1, 0.3, p) + 0.12 * sin(p * TAU * 3.0)
				arm_l = 0.38 * _ss(0.1, 0.3, p) - 0.12 * sin(p * TAU * 3.0)
			tail_boost = 1.0
		"spin":
			var c := _hop_curve(clampf(p * 1.15, 0.0, 1.0), bounce * 0.7)
			hop_h = c[0]
			squash = c[1]
			spin = TAU * _ss(0.15, 0.75, p)
			want_mood = "happy"
		"giggle":
			want_mood = "happy"
			squash = 1.0 + 0.06 * sin(p * TAU * 5.0) * (1.0 - p)
			head_roll += 0.14 * sin(p * TAU * 4.0) * (1.0 - p)
			hop_h = absf(sin(p * TAU * 2.5)) * 0.06 * bounce * (1.0 - p)
			tail_boost = 0.8
		"surprised":
			want_mood = "surprised"
			var c := _hop_curve(clampf(p * 1.6, 0.0, 1.0), 0.45)
			hop_h = c[0]
			squash = c[1]
			head_pitch -= 0.12 * sin(p * PI)
		"wave":
			want_mood = "happy"
			var up := _ss(0.0, 0.18, p) * (1.0 - _ss(0.85, 1.0, p))
			arm_r_fwd = -0.85 * up                          # paw lifts forward
			arm_r = (-0.12 + 0.22 * sin(p * TAU * 3.0)) * up  # side-to-side wave
			head_roll += 0.12 * sin(p * PI)
		"sad":
			want_mood = "sad"
			head_pitch += 0.28 * sin(minf(p * 2.0, 1.0) * PI * 0.5) * (1.0 - _ss(0.8, 1.0, p))
		"yawn":
			want_mood = "yawn"
			head_pitch -= 0.22 * sin(p * PI)
			squash = 1.0 + 0.05 * sin(p * PI)
		"tail_flick":
			tail_boost = 1.6 * sin(p * PI)
		"ear_twitch":
			if p < 0.1:
				_ears[randi() % 2][0].kick(-14.0)
		"look_around":
			_auto_look = Vector2(sin(p * TAU) * 0.8, 0.15 * sin(p * PI))
		"nod":
			want_mood = "happy"
			head_pitch += 0.22 * sin(p * TAU) * (1.0 - p)

	# ----- moods -> lids + mouth
	var mouth := "Mouth_cat"
	match want_mood:
		"happy":
			lid_up = 0.08
			lid_lo = 0.16
			mouth = "Mouth_smile"
		"surprised":
			lid_up = 0.0
			lid_lo = 0.0
			mouth = "Mouth_open"
		"sad":
			lid_up = 0.36
			lid_lo = 0.0
			mouth = "Mouth_sad"
		"yawn":
			lid_up = 0.7
			lid_lo = 0.0
			mouth = "Mouth_open" if p > 0.15 and p < 0.85 else "Mouth_cat"
		"sleep":
			lid_up = 1.0
			lid_lo = 0.0
			head_pitch += 0.18
			head_roll += 0.08
		"effort":
			lid_up = 0.45
			lid_lo = 0.15
	if _action == "giggle":
		mouth = "Mouth_open" if fmod(p * 8.0, 2.0) < 1.0 else "Mouth_smile"
	for m in _mouths:
		_mouths[m].visible = m == mouth
	if _bs_mesh:
		var want_bs := {
			"Smile": 1.0 if want_mood == "happy" else (0.65 if _action == "giggle" else 0.0),
			"Open": 1.0 if (want_mood == "surprised" or mouth == "Mouth_open") else 0.0,
			"Sad": 1.0 if want_mood == "sad" else 0.0,
			"Blink": maxf(_blink, 1.0 if want_mood == "sleep" else (0.28 if want_mood == "sad" else 0.0)),
		}
		var k_bs := 1.0 - exp(-delta * 16.0)
		for nm in _bs_idx:
			var cur: float = float(_bs_val.get(nm, 0.0))
			var nxt := lerpf(cur, float(want_bs.get(nm, 0.0)), k_bs)
			_bs_val[nm] = nxt
			_bs_mesh.set_blend_shape_value(int(_bs_idx[nm]), nxt)

	_lid_up.target = maxf(lid_up, _blink)
	_lid_lo.target = lid_lo
	var cu := clampf(_lid_up.step(delta), 0.0, 1.0)
	var cl := clampf(_lid_lo.step(delta), 0.0, 1.0)

	# ----- look-at: eyes lead, head follows (damped, clamped)
	var target := look_target if has_look else _auto_look
	if want_mood == "sleep":
		target = Vector2.ZERO
	var k := 10.0 if has_look else 3.0
	_look_v += ((target - _look) * k * k - _look_v * 2.0 * k) * delta
	_look += _look_v * delta
	head_yaw += _look.x * 0.42
	head_pitch -= _look.y * 0.26

	# ----- idle life: breathing + sway
	var breath_speed := 0.5 if want_mood == "sleep" else 1.0
	var breath := sin(t * TAU / 3.0 * breath_speed) * (0.022 if want_mood == "sleep" else 0.014)
	var sway: float = profile.get("sway", 1.0)
	head_yaw += sin(t * 0.45) * 0.05 * sway

	# ----- secondary motion: ears lag behind head yaw + random twitch
	var yaw_vel := (head_yaw - _prev_head_yaw) / maxf(delta, 0.001)
	_prev_head_yaw = head_yaw
	for e in 2:
		var s := 1.0 if e == 0 else -1.0
		var flap: Spring = _ears[e][0]
		var tilt: Spring = _ears[e][1]
		flap.target = (0.22 if want_mood == "sad" else 0.0) + (0.3 if want_mood == "sleep" else 0.0)
		flap.kick(-yaw_vel * s * 0.9 * delta * 60.0 * 0.02)
		tilt.target = 0.0
		if randf() < delta * 0.08:
			flap.kick(-8.0)
		var fa := flap.step(delta)
		var ta := tilt.step(delta)
		var ear := "ear_L" if e == 0 else "ear_R"
		_rot(ear, Vector3.FORWARD, fa * s)       # flap outward/inward
		_rot(ear, Vector3.RIGHT, ta)               # perk forward/back

	# ----- tail: sine + noise with per-segment follow-through
	var tail_amp: float = profile.get("tail", 0.3) * (1.0 + tail_boost)
	for i in 4:
		var sp: Spring = _tail[i]
		sp.target = sin(t * 1.7 * (1.0 + tail_boost) - i * 0.7) * tail_amp * (0.5 + i * 0.25) \
			+ sin(t * 0.37 + i) * 0.06
		_rot("tail_%d" % (i + 1), Vector3.UP, sp.step(delta))

	# ----- body
	_rot("head", Vector3.UP, head_yaw)
	_rot("head", Vector3.RIGHT, head_pitch)
	_rot("head", Vector3.BACK, head_roll)
	_rot("spine", Vector3.UP, head_yaw * 0.25)
	_rot("hips", Vector3.BACK, sin(t * 0.9) * 0.02 * sway)
	_rot("arm_L", Vector3.BACK, arm_l)
	_rot("arm_R", Vector3.BACK, arm_r)
	_rot("arm_R", Vector3.RIGHT, arm_r_fwd)
	for side in ["L", "R"]:
		_rot("eye_" + side, Vector3.UP, _look.x * 0.15)
		_rot("eye_" + side, Vector3.RIGHT, -_look.y * 0.12)
		_rot("lid_up_" + side, Vector3.RIGHT, -PI * (1.0 - cu))
		_rot("lid_lo_" + side, Vector3.RIGHT, PI * (1.0 - cl))
	_commit()
	var spine_i: int = _b.get("spine", -1)
	if spine_i >= 0:
		skel.set_bone_pose_scale(spine_i, Vector3(1.0 - breath * 0.5, 1.0 + breath, 1.0 - breath * 0.5))

	# ----- whole-body squash/stretch (volume preserving), hop and spin
	var side_s := 1.0 / sqrt(maxf(squash, 0.2))
	body_root.scale = Vector3(side_s, squash, side_s)
	body_root.position.y = hop_h
	body_root.rotation.y = spin
