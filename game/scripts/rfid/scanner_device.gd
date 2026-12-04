class_name ScannerDevice
extends Node3D
## Máy kiểm kê RFID cầm tay (mô phỏng máy tính di động RS36 gắn đầu đọc UHF RFID dạng súng).
## Gắn làm con của Camera3D người chơi. Gồm: mô hình 3D tự dựng, màn hình chạy app
## (SubViewport), đèn LED R/G/B, còi bíp, đầu đọc RFID và logic phiên kiểm kê.
##
## Hai loại phiên kiểm kê (chọn trên màn hình máy bằng phím M):
##   - Toàn bộ kho: quét hết mọi kiện hàng trong kho.
##   - Theo mã hàng: chỉ quét các kiện thuộc một mã (đầu đọc lọc EPC theo mã hàng).
##
## Phím:
##   M                : mở/đóng màn chọn phiên kiểm kê (lăn chuột chọn, Enter bắt đầu)
##   Chuột trái (giữ) : cò quét        T : Triggerless (quét liên tục, không cần giữ cò)
##   1 / 2 / 3        : tab Kiểm kê / Định vị / Báo cáo
##   [ / ]            : giảm / tăng công suất RF (5–30 dBm)
##   Lăn chuột        : chọn dòng ở tab Báo cáo     Enter : định vị mục đang chọn
##   E                : xác nhận đã tìm thấy hàng đang định vị (khi ở gần) -> tính là đã quét
##   R                : xoá dữ liệu kiểm kê         H : bật/tắt hiệu ứng thẻ được đọc
##   Tab              : đưa máy lên gần để đọc màn hình
##   P                : nộp báo cáo kiểm kê

const ScreenScript := preload("res://scripts/rfid/scanner_screen.gd")
const MODEL_PATH := "res://assets/scanner.glb"

const POSE_NORMAL := {"pos": Vector3(0.17, -0.18, -0.35), "rot": Vector3(21, -24, 8)}
const POSE_ZOOM := {"pos": Vector3(0.0, -0.003, -0.244), "rot": Vector3(80, 0, 0)}
const CONFIRM_DISTANCE := 1.5

var db: TagDB
var player: CharacterBody3D
var reader: RFIDReader
var tab := 0
var triggerless := false
var zoomed := false
var show_markers := true

## Kết quả kiểm kê: tag_idx -> {count, rssi, last}
var inv := {}
var total_reads := 0
var scan_time := 0.0
var reader_battery := 92
var host_battery := 87

var locate_expected := -1     # chỉ số trong db.expected (hoặc -1)
var locate_tag := -1          # chỉ số thẻ vật lý đang định vị (hoặc -1)
var locate_rssi := NAN
var locate_strength := 0.0
var confirmed := {}           # tag_idx -> true
var report_sel := 0
var menu_open := true         # màn chọn phiên kiểm kê (mở sẵn khi vào game)
var menu_sel := 0             # 0 = toàn bộ kho, 1.. = các mã hàng trong db.products()

var _trigger_held := false
var _model: Node3D
var _led_mat: StandardMaterial3D
var _led_flash := 0.0
var _screen_vp: SubViewport
var _pose_t := 0.0
var _report_cache: Array = []
var _report_dirty := true
var _beep_cooldown := 0.0
var _locate_beep_timer := 0.0
var _last_signal_time := -10.0
var _markers: Array[MeshInstance3D] = []
var _marker_life: Array[float] = []
var _highlights := {}
var _mission_label: Label
var _result_panel: PanelContainer
var _result_label: Label
var _start_time := 0.0

# Âm thanh
var _audio: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _tone_freq := 0.0
var _tone_left := 0
var _tone_total := 1
var _tone_amp := 0.0
var _phase := 0.0
const MIX_RATE := 22050.0


func setup(tag_db: TagDB, p: CharacterBody3D) -> void:
	db = tag_db
	player = p
	reader.db = db
	reader.set_exclude([player.get_rid()])
	_start_time = Time.get_ticks_msec() / 1000.0


func _ready() -> void:
	_build_model()
	_apply_pose(0.0)

	# Đầu đọc: luôn hướng theo tâm ngắm (con trực tiếp của camera), đặt ở vị trí anten.
	reader = RFIDReader.new()
	reader.name = "RFIDReader"
	reader.position = Vector3(0.15, -0.12, -0.38)
	get_parent().add_child.call_deferred(reader)
	reader.tag_read.connect(_on_tag_read)
	reader.locate_update.connect(_on_locate_update)

	_audio = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.12
	_audio.stream = gen
	_audio.volume_db = -6.0
	add_child(_audio)
	_audio.play()
	_playback = _audio.get_stream_playback()

	_build_hud()
	for i in 48:
		var m := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.06
		sm.height = 0.12
		sm.radial_segments = 8
		sm.rings = 4
		m.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		m.top_level = true
		add_child(m)
		_markers.append(m)
		_marker_life.append(0.0)


# ---------------------------------------------------------------- mô hình 3D

func _build_model() -> void:
	# Mô hình dựng trong Blender bằng tools/build_scanner.py
	_model = (load(MODEL_PATH) as PackedScene).instantiate()
	add_child(_model)
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Đèn LED báo trạng thái (2 đèn ở đầu máy)
	_led_mat = StandardMaterial3D.new()
	_led_mat.albedo_color = Color(0.05, 0.05, 0.05)
	_led_mat.emission_enabled = true
	_led_mat.emission = Color.BLACK
	_led_mat.emission_energy_multiplier = 4.0
	for nm in ["LED", "LED2"]:
		var led := _model.find_child(nm, true, false) as MeshInstance3D
		if led:
			led.material_override = _led_mat

	# Màn hình 5.5": SubViewport chạy giao diện app, gắn lên mặt "Screen" của mô hình
	_screen_vp = SubViewport.new()
	_screen_vp.size = Vector2i(ScreenScript.W, ScreenScript.H)
	_screen_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_screen_vp.disable_3d = true
	add_child(_screen_vp)
	var ui := Control.new()
	ui.set_script(ScreenScript)
	ui.dev = self
	_screen_vp.add_child(ui)

	var screen := _model.find_child("Screen", true, false) as MeshInstance3D
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_texture = _screen_vp.get_texture()
	screen.material_override = smat


func _apply_pose(t: float) -> void:
	var a: Dictionary = POSE_NORMAL
	var b: Dictionary = POSE_ZOOM
	var s := smoothstep(0.0, 1.0, t)
	position = (a["pos"] as Vector3).lerp(b["pos"], s)
	rotation_degrees = (a["rot"] as Vector3).lerp(b["rot"], s)


# ---------------------------------------------------------------- HUD nhiệm vụ

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_mission_label = Label.new()
	_mission_label.anchor_left = 1.0
	_mission_label.anchor_right = 1.0
	_mission_label.offset_left = -820
	_mission_label.add_theme_font_size_override("font_size", 15)
	_mission_label.offset_right = -16
	_mission_label.offset_top = 12
	_mission_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mission_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_mission_label.add_theme_constant_override("outline_size", 4)
	_mission_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_mission_label)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	_result_panel = PanelContainer.new()
	_result_panel.custom_minimum_size = Vector2(560, 0)
	_result_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_result_panel.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.08, 0.11, 0.92)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(24)
	sb.border_color = Color("f5b800")
	sb.set_border_width_all(2)
	_result_panel.add_theme_stylebox_override("panel", sb)
	_result_label = Label.new()
	_result_label.add_theme_font_size_override("font_size", 18)
	_result_panel.add_child(_result_label)
	center.add_child(_result_panel)


# ---------------------------------------------------------------- input

func _input(event: InputEvent) -> void:
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_trigger_held = event.pressed and captured
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var step := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
			if menu_open:
				menu_sel = clampi(menu_sel + step, 0, menu_options().size() - 1)
			elif tab == 2:
				var n := report_entries().size()
				report_sel = clampi(report_sel + step, 0, maxi(0, n - 1))
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_M:
			menu_open = not menu_open
			return
		if menu_open:
			# 1/2/3: đóng màn chọn (giữ phiên hiện tại) rồi chuyển tab
			if event.physical_keycode in [KEY_1, KEY_2, KEY_3]:
				menu_open = false
			elif event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER]:
				start_session(menu_options()[menu_sel]["cat"])
				return
			elif event.physical_keycode == KEY_TAB:
				zoomed = not zoomed
			if menu_open:
				return
		match event.physical_keycode:
			KEY_1: tab = 0
			KEY_2: tab = 1
			KEY_3:
				tab = 2
				_report_dirty = true
			KEY_T: triggerless = not triggerless
			KEY_TAB: zoomed = not zoomed
			KEY_BRACKETLEFT: reader.set_power(reader.power_dbm - 1)
			KEY_BRACKETRIGHT: reader.set_power(reader.power_dbm + 1)
			KEY_R: _clear_inventory()
			KEY_H: show_markers = not show_markers
			KEY_ENTER, KEY_KP_ENTER: _select_locate_target()
			KEY_E:
				if not player.flying:
					_try_confirm()
			KEY_P: _toggle_result()


func _clear_inventory() -> void:
	inv.clear()
	total_reads = 0
	scan_time = 0.0
	_report_dirty = true
	_beep(800, 0.12, 0.25)


## Lựa chọn trên màn chọn phiên: [{cat, title, count}], dòng đầu là toàn bộ kho.
func menu_options() -> Array:
	var out := [{"cat": "", "title": "TOÀN BỘ KHO", "count": db.tags.size() if db else 0}]
	if db:
		for p in db.products():
			out.append({"cat": p["cat"], "title": "%s  %s" % [p["sku"], p["name"]], "count": p["count"]})
	return out


## Bắt đầu phiên kiểm kê mới: xoá dữ liệu cũ, đặt lại định vị và xác nhận.
func start_session(cat: String) -> void:
	db.setup_session(cat)
	inv.clear()
	total_reads = 0
	scan_time = 0.0
	confirmed.clear()
	for h in _highlights.values():
		h.queue_free()
	_highlights.clear()
	locate_tag = -1
	locate_expected = -1
	locate_rssi = NAN
	locate_strength = 0.0
	report_sel = 0
	_report_dirty = true
	_result_panel.visible = false
	_start_time = Time.get_ticks_msec() / 1000.0
	menu_open = false
	tab = 0
	_beep(2000, 0.06, 0.3)


func _select_locate_target() -> void:
	if tab != 2:
		return
	var entries := report_entries()
	if entries.is_empty():
		return
	var e: Dictionary = entries[clampi(report_sel, 0, entries.size() - 1)]
	locate_tag = e["tag"]
	locate_expected = e["exp"]
	locate_rssi = NAN
	locate_strength = 0.0
	tab = 1
	_beep(1800, 0.06, 0.3)


func _try_confirm() -> void:
	if tab != 1 or locate_tag < 0 or confirmed.has(locate_tag):
		return
	var cam := get_parent() as Node3D
	var d := cam.global_position.distance_to(db.positions[locate_tag])
	if d <= CONFIRM_DISTANCE and locate_strength > 0.45:
		confirmed[locate_tag] = true
		# Tìm thấy bằng định vị: tính là đã kiểm kê
		if not inv.has(locate_tag):
			inv[locate_tag] = {"count": 1, "rssi": locate_rssi if not is_nan(locate_rssi) else -40.0,
					"last": Time.get_ticks_msec() / 1000.0}
		_report_dirty = true
		_add_highlight(locate_tag)
		_beep(2400, 0.08, 0.35)
		await get_tree().create_timer(0.1).timeout
		_beep(3200, 0.12, 0.35)
	else:
		_beep(300, 0.25, 0.3)   # còi báo lỗi: chưa đủ gần


# ---------------------------------------------------------------- vòng lặp

func _process(delta: float) -> void:
	# Tư thế máy (bình thường / đưa lên đọc màn hình)
	_pose_t = move_toward(_pose_t, 1.0 if zoomed else 0.0, delta * 4.0)
	_apply_pose(_pose_t)
	# Nhịp tay nhẹ khi đi
	if player and player.is_on_floor() and Vector2(player.velocity.x, player.velocity.z).length() > 0.5:
		var tt := Time.get_ticks_msec() / 1000.0
		position += Vector3(sin(tt * 8.0) * 0.003, absf(cos(tt * 8.0)) * 0.004, 0) * (1.0 - _pose_t)

	var scanning := (_trigger_held or triggerless) and tab != 2 and not menu_open and reader_battery > 0
	reader.scanning = scanning
	reader.mode = RFIDReader.Mode.LOCATE if tab == 1 else RFIDReader.Mode.INVENTORY
	reader.locate_target = locate_tag
	if scanning and tab == 0:
		scan_time += delta

	# Định vị: tín hiệu mất dần nếu không đọc được; bíp theo độ mạnh
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_signal_time > 0.35:
		locate_strength = move_toward(locate_strength, 0.0, delta * 1.5)
		if now - _last_signal_time > 0.6:
			locate_rssi = NAN
	if scanning and tab == 1 and locate_strength > 0.02:
		_locate_beep_timer -= delta
		if _locate_beep_timer <= 0.0:
			_locate_beep_timer = lerpf(0.8, 0.06, locate_strength)
			_beep(lerpf(1500, 3200, locate_strength), 0.04, lerpf(0.05, 0.6, locate_strength))

	# LED: xanh dương khi quét, xanh lá chớp khi đọc được thẻ
	_led_flash = maxf(0.0, _led_flash - delta)
	var led := Color.BLACK
	if _led_flash > 0.0:
		led = Color(0.1, 1.0, 0.2)
	elif scanning:
		led = Color(0.1, 0.35, 1.0)
	_led_mat.emission = led
	_led_mat.albedo_color = led

	_beep_cooldown -= delta
	_update_markers(delta)
	_update_audio()
	_update_mission_label()


func _on_tag_read(idx: int, rssi: float) -> void:
	total_reads += 1
	var now := Time.get_ticks_msec() / 1000.0
	if inv.has(idx):
		var e: Dictionary = inv[idx]
		e["count"] += 1
		e["rssi"] = rssi
		e["last"] = now
	else:
		inv[idx] = {"count": 1, "rssi": rssi, "last": now}
		_report_dirty = true
		_led_flash = 0.06
		if _beep_cooldown <= 0.0:
			_beep(2700, 0.03, 0.22)
			_beep_cooldown = 0.07
		if show_markers:
			_spawn_marker(idx)


func _on_locate_update(rssi: float) -> void:
	if is_nan(rssi):
		return
	_last_signal_time = Time.get_ticks_msec() / 1000.0
	locate_rssi = rssi if is_nan(locate_rssi) else lerpf(locate_rssi, rssi, 0.4)
	# -80 dBm -> 0, -35 dBm -> 1
	var target := clampf((locate_rssi + 80.0) / 45.0, 0.0, 1.0)
	locate_strength = lerpf(locate_strength, target, 0.5)
	_led_flash = 0.03


## Các thẻ đọc gần đây nhất (chỉ số thẻ), mới nhất trước.
func recent_reads(n: int) -> Array:
	var keys := inv.keys()
	keys.sort_custom(func(a, b): return inv[a]["last"] > inv[b]["last"])
	return keys.slice(0, n)


func locate_info() -> Dictionary:
	if locate_tag < 0 and locate_expected < 0:
		return {}
	var e: Dictionary = db.expected[locate_expected] if locate_expected >= 0 else {}
	var t: Dictionary = db.tags[locate_tag] if locate_tag >= 0 else {}
	var src := t if not t.is_empty() else e
	var where := "Vị trí hệ thống: khu %s" % src["zone"]
	return {"epc": src["epc"], "sku": src["sku"], "name": src["name"], "where": where,
			"confirmed": confirmed.has(locate_tag)}


func report_summary() -> Dictionary:
	var total := db.expected.size()
	var found := 0
	for idx in inv:
		if db.tags[idx]["expected"]:
			found += 1
	return {"title": db.session_title(), "expected": total, "found": found, "missing": total - found}


## Hàng chưa quét trong phiên hiện tại, sắp theo khu (chọn 1 dòng để định vị).
func report_entries() -> Array:
	if not _report_dirty:
		return _report_cache
	_report_dirty = false
	var missing := []
	for i in db.expected.size():
		var e: Dictionary = db.expected[i]
		if inv.has(e["tag"]):
			continue
		missing.append({"status": "CHƯA", "sku": e["sku"], "zone": e["zone"], "name": e["name"],
				"tag": e["tag"], "exp": i, "color": ScreenScript.BAD})
	missing.sort_custom(func(a, b): return a["zone"] < b["zone"])
	_report_cache = missing
	report_sel = clampi(report_sel, 0, maxi(0, _report_cache.size() - 1))
	return _report_cache


func _update_mission_label() -> void:
	if db == null:
		return
	if menu_open:
		_mission_label.text = "CHỌN PHIÊN KIỂM KÊ\nLăn chuột chọn Toàn bộ kho hoặc một mã hàng, Enter để bắt đầu\n(Tab: đưa máy lên gần để đọc màn hình)"
		return
	var r := report_summary()
	_mission_label.text = "KIỂM KÊ: %s\nĐã quét %d / %d (%.1f%%) • Chưa quét %d\nM: đổi phiên kiểm kê • P: nộp báo cáo" % [
		r["title"], r["found"], r["expected"], 100.0 * r["found"] / maxf(1, r["expected"]), r["missing"]]


func _toggle_result() -> void:
	if _result_panel.visible:
		_result_panel.visible = false
		return
	var r := report_summary()
	var accuracy: float = 100.0 * r["found"] / maxf(1, r["expected"])
	var minutes := (Time.get_ticks_msec() / 1000.0 - _start_time) / 60.0
	var by_zone := {}
	for e in report_entries():
		by_zone[e["zone"]] = by_zone.get(e["zone"], 0) + 1
	var zones := by_zone.keys()
	zones.sort_custom(func(a, b): return by_zone[a] > by_zone[b])
	var zone_txt := ", ".join(zones.slice(0, 5).map(func(z): return "%s (%d)" % [z, by_zone[z]]))
	_result_label.text = "BÁO CÁO KIỂM KÊ\n\n" + \
		"Phiên: %s\n" % r["title"] + \
		"Cần kiểm kê: %d kiện\n" % r["expected"] + \
		"Đã quét: %d   •   Chưa quét: %d\n" % [r["found"], r["missing"]] + \
		("Khu còn sót nhiều nhất: %s\n" % zone_txt if r["missing"] > 0 else "Đã kiểm kê đủ toàn bộ!\n") + \
		"Tổng lượt đọc: %d   •   Thời gian: %.1f phút\n\n" % [total_reads, minutes] + \
		"ĐỘ PHỦ KIỂM KÊ: %.1f%%\n\n(P để đóng, có thể tiếp tục kiểm kê)" % accuracy
	_result_panel.visible = true


# ---------------------------------------------------------------- hiệu ứng

func _spawn_marker(idx: int) -> void:
	for i in _markers.size():
		if _marker_life[i] <= 0.0:
			var m := _markers[i]
			# đặt trên mặt trên của kiện hàng để không bị chính kiện che mất
			m.global_position = db.positions[idx] + Vector3.UP * (db.tags[idx]["size"].y * 0.5 + 0.05)
			var col := ScreenScript.GOOD
			(m.material_override as StandardMaterial3D).albedo_color = col
			m.visible = true
			_marker_life[i] = 0.6
			return


func _update_markers(delta: float) -> void:
	for i in _markers.size():
		if _marker_life[i] > 0.0:
			_marker_life[i] -= delta
			var m := _markers[i]
			var k := clampf(_marker_life[i] / 0.6, 0.0, 1.0)
			(m.material_override as StandardMaterial3D).albedo_color.a = k * 0.9
			m.scale = Vector3.ONE * (1.6 - k * 0.6)
			if _marker_life[i] <= 0.0:
				m.visible = false


func _add_highlight(idx: int) -> void:
	var t: Dictionary = db.tags[idx]
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = (t["size"] as Vector3) + Vector3.ONE * 0.04
	m.mesh = b
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.2, 0.9, 0.4, 0.35)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true
	add_child(m)
	m.global_position = t["pos"]
	_highlights[idx] = m


# ---------------------------------------------------------------- âm thanh

func _beep(freq: float, dur: float, amp: float) -> void:
	_tone_freq = freq
	_tone_total = maxi(1, int(dur * MIX_RATE))
	_tone_left = _tone_total
	_tone_amp = amp


func _update_audio() -> void:
	if _playback == null:
		return
	var n := _playback.get_frames_available()
	for i in n:
		var v := 0.0
		if _tone_left > 0:
			var k := float(_tone_total - _tone_left)
			var env := minf(1.0, minf(k / 60.0, _tone_left / 120.0))  # chống lách cách
			# sóng vuông làm mềm giống còi piezo
			v = _tone_amp * env * clampf(sin(_phase) * 3.0, -1.0, 1.0)
			_phase += TAU * _tone_freq / MIX_RATE
			_tone_left -= 1
		_playback.push_frame(Vector2(v, v))
