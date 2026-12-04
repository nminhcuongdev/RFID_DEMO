class_name RFIDReader
extends Node3D
## Mô phỏng đầu đọc UHF RFID (thông số theo RS35/RS36 UHF RFID Reader):
##  - EPC Class1 Gen2 V2, anten phân cực tròn
##  - Công suất RF 5–30 dBm (26 mức), tầm đọc danh định 8+ m ở 30 dBm
##  - Tốc độ đọc nhanh nhất 900+ tags/s (chế độ nhiều thẻ ~600 tags/s)
## Node này đặt ở mặt anten; anten chiếu theo trục -Z của node.
##
## Mô hình sóng (đơn giản hoá):
##  - Tầm tối đa giảm theo công suất: R = 8 m * 10^((P-30)/20) (suy hao không gian tự do)
##  - Búp sóng hình nón, suy giảm theo góc lệch khỏi trục anten
##  - Vật cản trên đường truyền làm suy hao (kệ sắt nhiều, thùng giấy ít, tường gần như chặn)
##  - Mỗi vòng kiểm kê, thẻ có biên độ dư (link margin) càng lớn thì càng dễ đọc được
##  - RSSI tính theo công suất, khoảng cách, góc và vật cản

signal tag_read(tag_idx: int, rssi: float)
## Phát mỗi vòng ở chế độ định vị: rssi = NAN nếu không đọc được thẻ mục tiêu.
signal locate_update(rssi: float)

enum Mode { INVENTORY, LOCATE }

const MIN_POWER := 5
const MAX_POWER := 30
const RANGE_AT_MAX := 8.0          # m ở 30 dBm
const BEAM_HALF_ANGLE := 45.0      # độ, tới mép này suy hao BEAM_EDGE_LOSS
const BEAM_EDGE_LOSS := 10.0       # dB
const ROUNDS_PER_SEC := 20.0       # số vòng inventory mô phỏng mỗi giây
const MAX_READ_RATE := 900.0       # tags/s
const RAYCASTS_PER_ROUND := 120
const OCCLUSION_CACHE_SEC := 0.6
const BLOCKED := 999.0           # suy hao "vô hạn": bị chặn hẳn

var db: TagDB
var power_dbm := 30
var mode := Mode.INVENTORY
var locate_target := -1
var scanning := false
## Tag được đọc trong giây vừa qua (để tính tốc độ đọc).
var read_rate := 0.0

var _accum := 0.0
var _rng := RandomNumberGenerator.new()
var _occl_db := {}        # tag_idx -> suy hao vật cản (dB)
var _occl_time := {}      # tag_idx -> thời điểm tính
var _occl_from := {}      # tag_idx -> vị trí đầu đọc khi tính
var _reads_window: Array[float] = []
var _exclude: Array[RID] = []
## Thống kê vòng gần nhất (để gỡ lỗi): trong tầm, trong búp sóng, bị chặn, chưa tính, thiếu biên độ, đọc được
var stats := {}


func max_range() -> float:
	return RANGE_AT_MAX * pow(10.0, (power_dbm - MAX_POWER) / 20.0)


func set_power(p: int) -> void:
	power_dbm = clampi(p, MIN_POWER, MAX_POWER)


func set_exclude(rids: Array[RID]) -> void:
	_exclude = rids


func _physics_process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	while not _reads_window.is_empty() and now - _reads_window[0] > 1.0:
		_reads_window.pop_front()
	read_rate = _reads_window.size()

	if not scanning or db == null:
		_accum = 0.0
		return
	_accum += delta
	var step := 1.0 / ROUNDS_PER_SEC
	while _accum >= step:
		_accum -= step
		_inventory_round(now)


func _inventory_round(now: float) -> void:
	var origin := global_position
	var forward := -global_basis.z.normalized()
	var r := max_range()
	var cos_limit := cos(deg_to_rad(BEAM_HALF_ANGLE * 1.6))
	var raycasts := 0
	var readable: Array = []   # [tag_idx, rssi, margin]
	var st := {"range": 0, "cone": 0, "blocked": 0, "pending": 0, "weak": 0, "ok": 0}

	# Kiểm kê: chỉ đọc các thẻ thuộc phiên hiện tại (lọc EPC theo mã hàng)
	var indices: Array = db.session_tags if mode == Mode.INVENTORY else [locate_target]
	for i in indices:
		if i < 0:
			continue
		var to: Vector3 = db.positions[i] - origin
		var d := to.length()
		if d > r or d < 0.01:
			continue
		st["range"] += 1
		var dir := to / d
		var c := forward.dot(dir)
		if c < cos_limit:
			continue
		st["cone"] += 1
		var angle := rad_to_deg(acos(clampf(c, -1.0, 1.0)))
		var gain_db := -BEAM_EDGE_LOSS * pow(angle / BEAM_HALF_ANGLE, 2.0)

		# Suy hao vật cản (có cache vì raycast tốn kém)
		var occl: float = _occl_db.get(i, NAN)
		var stale: bool = is_nan(occl) or now - _occl_time.get(i, 0.0) > OCCLUSION_CACHE_SEC \
				or origin.distance_to(_occl_from.get(i, origin)) > 0.4
		if stale and raycasts < RAYCASTS_PER_ROUND:
			occl = _occlusion_db(origin, i, dir, d)
			_occl_db[i] = occl
			_occl_time[i] = now
			_occl_from[i] = origin
			raycasts += 1
		if is_nan(occl):
			st["pending"] += 1
			continue
		if occl >= BLOCKED:
			st["blocked"] += 1
			continue

		# Biên độ dư: 20log10(R/d) là phần dư do khoảng cách, trừ suy hao góc + vật cản
		var margin := 20.0 * log(r / d) / log(10.0) + gain_db - occl
		if margin <= 0.0:
			st["weak"] += 1
			continue
		st["ok"] += 1
		var rssi := (power_dbm - 30) - 48.0 - 20.0 * log(maxf(d, 0.15)) / log(10.0) + gain_db - occl
		rssi = clampf(rssi + _rng.randfn(0.0, 1.5), -95.0, -25.0)
		readable.append([i, rssi, margin])

	stats = st
	if mode == Mode.LOCATE:
		var got := NAN
		for e in readable:
			if _rng.randf() < clampf(e[2] / 6.0, 0.15, 1.0):
				got = e[1]
		locate_update.emit(got)
		if not is_nan(got):
			_reads_window.append(now)
		return

	# Giới hạn số thẻ đọc mỗi vòng theo tốc độ tối đa; ưu tiên ngẫu nhiên (giống thuật toán Q động)
	readable.shuffle()
	var budget := int(MAX_READ_RATE / ROUNDS_PER_SEC)
	for e in readable:
		if budget <= 0:
			break
		# Thẻ gần mép tầm/ bị che nhiều thì xác suất đọc mỗi vòng thấp
		if _rng.randf() > clampf(e[2] / 4.0, 0.1, 1.0):
			continue
		budget -= 1
		_reads_window.append(now)
		tag_read.emit(e[0], e[1])


## Bắn tia từ anten tới gần thẻ, cộng suy hao theo loại vật cản gặp phải.
## Trả BLOCKED nếu bị tường/sàn chặn hẳn.
func _occlusion_db(origin: Vector3, idx: int, dir: Vector3, d: float) -> float:
	var size: Vector3 = db.tags[idx]["size"]
	var stop := d - minf(size.x, minf(size.y, size.z)) * 0.5 - 0.03
	if stop <= 0.05:
		return 0.0
	var space := get_world_3d().direct_space_state
	var loss := 0.0
	var from := origin
	var target := origin + dir * stop
	for _n in 6:
		var q := PhysicsRayQueryParameters3D.create(from, target)
		q.exclude = _exclude
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var owner_name := String(hit.collider.get_parent().name).to_lower()
		if owner_name.contains("dinding") or owner_name.contains("gerbang"):
			return BLOCKED                # tường / cổng: chặn hẳn
		elif owner_name.contains("lemari") or owner_name.contains("rangka") or owner_name.contains("besi"):
			loss += 2.0                   # kệ, khung sắt: kim loại phản xạ, che một phần
		elif owner_name.contains("lantai"):
			return BLOCKED                # sàn
		else:
			loss += 0.5                   # thùng giấy, bao, nhựa: mỗi mặt xuyên qua
		from = hit.position + dir * 0.03
		if from.distance_to(origin) >= stop:
			break
	return loss
