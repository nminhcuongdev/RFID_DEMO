extends Node3D
## Nạp nhà kho (xuất từ warehouse6.blend), tạo va chạm cho mọi mesh,
## rồi đặt người chơi lên sàn.

const WAREHOUSE_PATH := "res://assets/warehouse6.glb"
## Tên node (Empty/Camera trong Blender) dùng làm điểm xuất phát, nếu có.
const SPAWN_NAMES := ["PlayerStart", "Spawn", "SpawnPoint"]
const LAMPS_PATH := "res://assets/lamps.json"
const LAMP_COLOR := Color(1.0, 0.95, 0.85)  # trắng hơi ấm
const LAMP_ENERGY := 6.0

var tag_db: TagDB
var scanner: ScannerDevice
var _lamp_lights: Array[Light3D] = []
var _lights_on := true

@onready var player: CharacterBody3D = $Player
@onready var help_label: Label = $HUD/Help


func _ready() -> void:
	_apply_gpu_workarounds()
	var scene := load(WAREHOUSE_PATH) as PackedScene
	if scene == null:
		push_error("Không nạp được %s" % WAREHOUSE_PATH)
		return
	var warehouse := scene.instantiate()
	warehouse.name = "Warehouse"
	add_child(warehouse)

	var count := _add_collisions(warehouse)
	print("Đã tạo va chạm cho %d mesh" % count)
	print("Đã đặt %d đèn" % _add_lamp_lights())

	# Thẻ RFID trên các kiện hàng + phiên kiểm kê + máy quét cầm tay
	tag_db = TagDB.new()
	tag_db.name = "TagDB"
	add_child(tag_db)
	if tag_db.load_tags():
		tag_db.setup_session("")   # mặc định toàn bộ kho; người chơi chọn lại bằng phím M
		print("Thẻ RFID: %d | mã hàng: %d" % [tag_db.tags.size(), tag_db.products().size()])
	scanner = ScannerDevice.new()
	scanner.name = "Scanner"
	player.get_node("Head/Camera3D").add_child(scanner)
	scanner.setup(tag_db, player)

	# Chờ server vật lý nhận các collider mới rồi mới dò sàn.
	player.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_place_player(warehouse)
	player.set_physics_process(true)
	_debug_screenshot()


## SDFGI trên GPU Intel (đã gặp trên Intel Arc 140V) làm cả cảnh cháy trắng,
## nên tắt SDFGI khi chạy trên GPU Intel. GPU khác giữ nguyên cấu hình.
## Ép bật/tắt bằng tham số: -- --sdfgi=on | --sdfgi=off
func _apply_gpu_workarounds() -> void:
	var env: Environment = $WorldEnvironment.environment
	var vendor := RenderingServer.get_video_adapter_vendor()
	var sdfgi_on := not vendor.to_lower().contains("intel")
	for arg in OS.get_cmdline_user_args():
		if arg == "--sdfgi=on":
			sdfgi_on = true
		elif arg == "--sdfgi=off":
			sdfgi_on = false
	env.sdfgi_enabled = sdfgi_on
	print("GPU: %s %s | SDFGI: %s" % [vendor, RenderingServer.get_video_adapter_name(), "bật" if sdfgi_on else "tắt"])


## Dùng để kiểm tra: godot --path . -- --screenshot=out.png
## Chờ 2 giây, chụp màn hình, in vị trí người chơi rồi thoát.
func _debug_screenshot() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			await get_tree().create_timer(1.0).timeout
			var start := player.global_position
			Input.action_press("move_forward")
			await get_tree().create_timer(2.0).timeout
			Input.action_release("move_forward")
			await get_tree().create_timer(0.5).timeout
			print("Đi tới 2s: ", start, " -> ", player.global_position, " | trên sàn: ", player.is_on_floor())
			# Giả lập kéo chuột sang phải + lên trên để kiểm tra xoay góc nhìn.
			var yaw0 := player.rotation_degrees.y
			var mm := InputEventMouseMotion.new()
			mm.relative = Vector2(400, -150)
			Input.parse_input_event(mm)
			await get_tree().process_frame
			await get_tree().process_frame
			print("Xoay chuột: yaw %.1f -> %.1f, pitch %.1f" % [yaw0, player.rotation_degrees.y, player.get_node("Head").rotation_degrees.x])
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--screenshot="))
			get_tree().quit()
		elif arg.begins_with("--devshot="):
			await _device_shots(arg.trim_prefix("--devshot="))
			get_tree().quit()
		elif arg.begins_with("--rfidtest="):
			await _rfid_test(arg.trim_prefix("--rfidtest="))
			get_tree().quit()

## Kiểm tra máy quét: quét vừa đi vừa xoay một vòng, in thống kê, chụp các màn hình.
## Chọn phiên bằng -- --session=<mã loại, vd jerrycan> (bỏ trống = toàn bộ kho).
func _rfid_test(prefix: String) -> void:
	await get_tree().create_timer(1.0).timeout
	await _shot(prefix + "_menu.png")
	var cat := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--session="):
			cat = arg.trim_prefix("--session=")
	scanner.start_session(cat)
	print("Phiên: %s | cần kiểm kê %d kiện" % [tag_db.session_title(), tag_db.expected.size()])
	var cam: Camera3D = player.get_node("Head/Camera3D")
	scanner.triggerless = true
	Input.action_press("move_forward")
	for i in 120:   # 4 giây, xoay 360 độ
		player.rotate_y(TAU / 120.0)
		await get_tree().create_timer(1.0 / 30.0).timeout
	Input.action_release("move_forward")
	print("Vòng cuối: ", scanner.reader.stats)
	print("Quét 4s: thẻ duy nhất %d | tổng lượt đọc %d" % [scanner.inv.size(), scanner.total_reads])
	# Đi dọc nhà kho (bay để không vướng), hướng máy quét sang hai bên
	player.flying = true
	player.global_position = Vector3(2.2, 0.07, 13.0)
	player.rotation.y = 0.0
	for i in 240:   # 8 giây, ~3 m/s, quét trái phải
		player.global_position.z -= 3.0 / 30.0
		player.rotation.y = sin(i / 15.0) * 1.3
		await get_tree().create_timer(1.0 / 30.0).timeout
	player.flying = false
	print("Đi dọc kho 8s: ", scanner.reader.stats)
	print("Quét 4s: thẻ duy nhất %d | tổng lượt đọc %d | tốc độ %.0f tags/s | công suất %d dBm" % [
		scanner.inv.size(), scanner.total_reads, scanner.reader.read_rate, scanner.reader.power_dbm])
	await _shot(prefix + "_scan.png")
	scanner.triggerless = false
	scanner.zoomed = true
	await get_tree().create_timer(0.5).timeout
	await _shot(prefix + "_inventory.png")
	scanner.tab = 2
	scanner._report_dirty = true
	await get_tree().create_timer(0.3).timeout
	await _shot(prefix + "_report.png")
	var r := scanner.report_summary()
	print("Báo cáo: ", r)

	# Định vị: chọn kiện chưa quét đầu tiên, dịch tới gần và dò
	var entries := scanner.report_entries()
	scanner.report_sel = 0
	scanner._select_locate_target()
	if scanner.locate_tag >= 0:
		var target: Vector3 = tag_db.positions[scanner.locate_tag]
		print("Định vị %s tại %s" % [tag_db.tags[scanner.locate_tag]["sku"], target])
		scanner.triggerless = true
		for d in [6.0, 3.0, 1.0]:
			var dir := (Vector3(player.global_position.x, 0, player.global_position.z) - Vector3(target.x, 0, target.z)).normalized()
			player.flying = true
			player.global_position = Vector3(target.x, 0.05, target.z) + dir * d
			player.look_at(Vector3(target.x, player.global_position.y, target.z))
			cam.look_at(target)
			await get_tree().create_timer(1.5).timeout
			print("  cách %.0f m: RSSI %s | độ mạnh %.2f" % [d, str(scanner.locate_rssi), scanner.locate_strength])
		await _shot(prefix + "_locate.png")
		scanner._try_confirm()
		await get_tree().create_timer(0.3).timeout
		print("  xác nhận: ", scanner.confirmed.has(scanner.locate_tag))
	else:
		print("Không có mục để định vị, entries=", entries.size())
	scanner._toggle_result()
	await get_tree().create_timer(0.2).timeout
	await _shot(prefix + "_result.png")


## Chụp máy quét: tư thế cầm bình thường, đưa lên xem màn hình, và 2 góc trưng bày.
func _device_shots(prefix: String) -> void:
	await get_tree().create_timer(1.5).timeout
	scanner.start_session("")
	player.rotation.y = deg_to_rad(150)
	scanner.triggerless = true
	await get_tree().create_timer(1.0).timeout
	await _shot(prefix + "_hold.png")
	scanner.zoomed = true
	await get_tree().create_timer(0.6).timeout
	await _shot(prefix + "_zoom.png")
	scanner.zoomed = false
	scanner.set_process(false)   # khoá tư thế để đặt góc trưng bày
	for v in [[Vector3(0.0, -0.04, -0.42), Vector3(15, 140, 0), "_show1.png"],
			[Vector3(0.0, -0.03, -0.40), Vector3(10, -100, 0), "_show2.png"]]:
		scanner.position = v[0]
		scanner.rotation_degrees = v[1]
		await get_tree().create_timer(0.3).timeout
		await _shot(prefix + v[2])
	scanner.set_process(true)


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F1:
			help_label.visible = not help_label.visible
		elif event.physical_keycode == KEY_L:
			_lights_on = not _lights_on
			for l in _lamp_lights:
				l.visible = _lights_on


## Đặt 1 đèn chiếu (SpotLight3D) chiếu xuống dưới mỗi bóng đèn trong lamps.json
## (file do tools/export_glb.py tạo khi xuất từ Blender).
func _add_lamp_lights() -> int:
	var f := FileAccess.open(LAMPS_PATH, FileAccess.READ)
	if f == null:
		push_warning("Không có %s, bỏ qua đèn" % LAMPS_PATH)
		return 0
	var data: Array = JSON.parse_string(f.get_as_text())
	var holder := Node3D.new()
	holder.name = "LampLights"
	add_child(holder)
	for item in data:
		var p: Array = item["pos"]
		var spot := SpotLight3D.new()
		spot.position = Vector3(p[0], p[1] - 0.12, p[2])
		spot.rotation_degrees = Vector3(-90, 0, 0)  # SpotLight chiếu theo -Z -> quay xuống dưới
		spot.light_color = LAMP_COLOR
		spot.light_energy = LAMP_ENERGY
		spot.spot_range = 14.0
		spot.spot_angle = 70.0
		spot.spot_attenuation = 0.8
		spot.shadow_enabled = true
		spot.light_indirect_energy = 1.5
		holder.add_child(spot)
		_lamp_lights.append(spot)
	return data.size()


func _add_collisions(root: Node) -> int:
	var n := 0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.is_visible_in_tree():
			continue
		m.create_trimesh_collision()
		n += 1
	return n


func _place_player(warehouse: Node) -> void:
	# 1) Điểm xuất phát đặt sẵn trong Blender.
	for nm in SPAWN_NAMES:
		var marker := warehouse.find_child(nm, true, false) as Node3D
		if marker:
			player.global_position = marker.global_position
			player.rotation.y = marker.global_rotation.y
			return

	# 2) Camera trong file Blender (nếu có): xuất phát tại vị trí/hướng của camera.
	# 3) Nếu không: giữa nhà kho. Cả hai đều đứng trên sàn ngay bên dưới.
	var aabb := _world_aabb(warehouse)
	var center := aabb.get_center()
	var cams := warehouse.find_children("*", "Camera3D", true, false)
	if not cams.is_empty():
		var cam := cams[0] as Camera3D
		cam.current = false
		center = cam.global_position
		player.rotation.y = cam.global_rotation.y
	var floor_y := _lowest_hit_y(Vector3(center.x, aabb.end.y + 1.0, center.z), aabb.position.y - 1.0)
	if is_nan(floor_y):
		floor_y = aabb.position.y
	player.global_position = Vector3(center.x, floor_y + 0.05, center.z)
	print("Kích thước nhà kho: ", aabb.size, " | vị trí xuất phát: ", player.global_position)


func _world_aabb(root: Node) -> AABB:
	var result := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var box: AABB = m.global_transform * m.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result


## Bắn tia từ trên xuống, xuyên qua mọi bề mặt, trả về độ cao của mặt thấp nhất.
func _lowest_hit_y(from: Vector3, to_y: float) -> float:
	var space := get_world_3d().direct_space_state
	var lowest := NAN
	var origin := from
	for i in 64:
		var q := PhysicsRayQueryParameters3D.create(origin, Vector3(from.x, to_y, from.z))
		q.exclude = [player.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		if hit.normal.y > 0.7:  # chỉ tính mặt hướng lên (sàn), bỏ qua mặt dưới
			lowest = hit.position.y
		origin = hit.position + Vector3.DOWN * 0.01
	return lowest
