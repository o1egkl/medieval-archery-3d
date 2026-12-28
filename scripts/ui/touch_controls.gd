extends Control

const CANCEL_OFFSET := Vector2(0, -171)
const CANCEL_HINT_GAP := 180.0
const BOW_SWIPE_RISE := 152.0
const CANCEL_RADIUS := 68.0
const GOLD := Color("#f4cc79")
const INK := Color("#291b15dd")
var camera: Camera3D
var aim_id := -1
var last_aim_position := Vector2.ZERO
var bow_id := -1
var aimed := false
var tutorial := true
var cancel_glow := 0.0
var bow_start := Vector2.ZERO
var swipe_background := StyleBoxFlat.new()

func _ready() -> void:
	swipe_background.bg_color = Color("#291b1599")
	swipe_background.set_corner_radius_all(30)
	tutorial = not SaveManager.get_setting("touch_learned", false)
	visibility_changed.connect(_reset_fingers)
	camera.shot_fired.connect(_on_shot)

func _on_shot(_origin: Vector3, _velocity: Vector3) -> void:
	if camera.is_touch_mode and tutorial and aimed:
		tutorial = false
		SaveManager.set_setting("touch_learned", true)
		queue_redraw()

func _reset_fingers() -> void:
	cancel_glow = 0.0
	aim_id = -1
	bow_id = -1
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_reset_fingers()

func update_draw(drawing: bool) -> void:
	if not drawing:
		bow_id = -1
		cancel_glow = 0.0
	queue_redraw()

func bow_center() -> Vector2:
	if GameConfig.android_ui:
		return Vector2(148 if SaveManager.get_setting("left_handed", false) else size.x - 148, size.y - 184)
	return Vector2(132 if SaveManager.get_setting("left_handed", false) else size.x - 132, size.y - 176)

func _aim_center(bow: Vector2) -> Vector2:
	return Vector2(size.x - bow.x, bow.y)

func _cancel_center(bow: Vector2) -> Vector2:
	if GameConfig.android_ui:
		return _aim_center(bow) + Vector2.UP * CANCEL_HINT_GAP
	return bow + CANCEL_OFFSET

func _cancel_touch() -> void:
	camera.cancel_draw()
	if GameConfig.android_ui:
		AudioManager.vibrate(18)

func _input(event: InputEvent) -> void:
	if not camera.input_enabled or not get_parent().is_visible_in_tree():
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	var bow := bow_center()
	var android := GameConfig.android_ui
	var over_cancel: bool = event.position.distance_to(_cancel_center(bow)) <= (CANCEL_RADIUS if android else 64.0)
	if android and event.index == bow_id:
		# Keep the original upward bow swipe as a one-thumb shortcut.
		var rise: float = bow_start.y - event.position.y
		var aligned: bool = absf(event.position.x - bow.x) <= 90.0
		cancel_glow = smoothstep(0.0, 110.0, rise) if aligned else 0.0
		queue_redraw()
		over_cancel = over_cancel or (aligned and rise >= 84.0 and event.position.y <= bow.y - BOW_SWIPE_RISE)
	# Own each gesture until release, even if the finger crosses another button.
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			if event.position.y < (104 if android else 90) or (camera.is_drawing and not camera.is_touch_mode):
				return
			camera._set_touch_mode(true)
			if camera.is_drawing and over_cancel:
				_cancel_touch()
			elif event.position.distance_to(bow) <= (102.0 if android else 91.0):
				if not camera.is_drawing:
					bow_id = event.index
					bow_start = event.position
					camera.begin_draw("touch")
			elif aim_id == -1:
				aim_id = event.index
				last_aim_position = event.position
				if android:
					queue_redraw()
		elif event.index == bow_id:
			if event.canceled:
				camera.cancel_draw()
			elif over_cancel:
				_cancel_touch()
			else:
				camera.end_touch_draw()
		elif event.index == aim_id:
			aim_id = -1
			queue_redraw()
		else:
			return
	elif event.index == aim_id:
		# Web drag.relative can include a second finger's movement.
		# Measure only positions reported by the finger that owns the aim.
		var motion: Vector2 = event.position - last_aim_position
		last_aim_position = event.position
		var sens := float(SaveManager.get_setting("aim_sensitivity", 1.0))
		camera.aim_by(motion, sens * lerpf(0.0015, 0.0007, camera.draw_ratio))
		if not aimed and not motion.is_zero_approx():
			aimed = true
			queue_redraw()
	elif event.index == bow_id and over_cancel:
		_cancel_touch()
	get_viewport().set_input_as_handled()

func _caption(center: Vector2, label: String, pixels: int, width: int) -> void:
	var font := LocalizationManager.ui_font
	var line := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
	if line.x > width:
		pixels = floori(pixels * width / line.x)
	var baseline := (font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5
	draw_string(font, center + Vector2(-width * 0.5, baseline), label, HORIZONTAL_ALIGNMENT_CENTER, width, pixels, Color.WHITE)

func _draw_swipe_hint() -> void:
	# Visual cue only. The same drag gesture works anywhere on the field.
	draw_set_transform(_aim_center(bow_center()), 0)
	draw_style_box(swipe_background, Rect2(-114, -74, 228, 148))
	for side in [-1.0, 1.0]:
		var tip := Vector2(side * 82, -21)
		draw_line(Vector2(side * 39, -21), tip, GOLD, 4, true)
		var back := tip - Vector2(side * 12, 0)
		draw_polyline(PackedVector2Array([back + Vector2.UP * 11, tip, back + Vector2.DOWN * 11]), GOLD, 4, true)
	# Pointing hand with a contact arc above the fingertip.
	draw_arc(Vector2(-7, -38), 13, PI, TAU, 20, GOLD, 3, true)
	var hand := PackedVector2Array([
		Vector2(-13, 14), Vector2(-30, -9), Vector2(-28, -15), Vector2(-22, -16),
		Vector2(-12, -8), Vector2(-12, -37), Vector2(-9, -41), Vector2(-5, -41),
		Vector2(-2, -37), Vector2(-2, -23), Vector2(4, -23), Vector2(8, -19),
		Vector2(14, -19), Vector2(18, -15), Vector2(23, -15), Vector2(27, -10),
		Vector2(25, 5), Vector2(20, 14), Vector2(-13, 14)
	])
	draw_polyline(hand, Color.WHITE, 3, true)
	_caption(Vector2(0, 43), LocalizationManager.t("touch_swipe"), 22, 206)
	draw_set_transform(Vector2.ZERO, 0)

func _draw() -> void:
	var android := GameConfig.android_ui
	if android and aim_id == -1:
		_draw_swipe_hint()
	var b := bow_center()
	var drawing: bool = camera.is_drawing
	var ratio: float = camera.draw_ratio
	if android:
		draw_set_transform(b, 0, Vector2.ONE * 1.14)
		b = Vector2.ZERO
	draw_circle(b, 82, INK)
	draw_arc(b, 78, 0, TAU, 80, GOLD, 3, true)
	draw_arc(b, 71, 0, TAU, 80, Color("#906943"), 2, true)
	# Bow, string and arrow
	var o := b - Vector2(0, 13)
	draw_arc(o - Vector2(18, 0), 39, -1.13, 1.13, 36, GOLD, 5, true)
	draw_polyline(PackedVector2Array([o + Vector2(-2,-35), o + Vector2(-10 - ratio * 22,0), o + Vector2(-2,35)]), Color.WHITE, 2, true)
	draw_line(o - Vector2(33,0), o + Vector2(39,0), GOLD, 3, true)
	draw_colored_polygon(PackedVector2Array([o + Vector2(42,0), o + Vector2(28,-7), o + Vector2(28,7)]), GOLD)
	_caption(b + Vector2(0,43), "%d%%" % roundi(ratio * 100) if drawing else LocalizationManager.t("touch_draw"), 20, 102)
	if drawing:
		var col := Color.WHITE if ratio < 0.3 else (GOLD if ratio < 0.8 else Color("#75f59a"))
		if camera.fatigued:
			col = Color(1, 0.2, 0.14, 0.7 + sin(Time.get_ticks_msec() * 0.012) * 0.3)
		draw_arc(b, 84, -PI/2, -PI/2 + TAU * ratio, 90, col, 9, true)
	draw_set_transform(Vector2.ZERO, 0)
	if drawing:
		var c := _cancel_center(bow_center())
		if android:
			draw_set_transform(c, 0, Vector2.ONE * 1.2)
			c = Vector2.ZERO
		draw_circle(c, 56, Color("#932e26de").lerp(Color("#f33a28"), cancel_glow))
		draw_arc(c, 55, 0, TAU, 60, GOLD, 2, true)
		for sign_x in [-1,1]:
			draw_line(c + Vector2(-14 * sign_x,-24), c + Vector2(14 * sign_x,4), Color.WHITE, 4, true)
		_caption(c + Vector2(0,25), LocalizationManager.t("touch_cancel"), 18, 78)
		draw_set_transform(Vector2.ZERO, 0)
	if tutorial:
		var key := "touch_hold" if aimed else "touch_aim"
		if drawing and (not aimed or ratio < 0.18):
			key = "touch_aim"
		elif drawing:
			key = "touch_fire"
		if android and key == "touch_aim" and aim_id == -1:
			return
		var hint := Vector2(size.x / 2, size.y - 80)
		draw_line(hint - Vector2(222,0), hint + Vector2(222,0), INK, 54)
		_caption(hint, LocalizationManager.t(key), 23, 422)
