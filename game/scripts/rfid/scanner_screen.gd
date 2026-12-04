extends Control
## Giao diện app trên màn hình máy (5.5", 720x1440 -> vẽ ở 360x720).
## Ba tab giống app RFID trên máy thật: Kiểm kê (Inventory), Định vị (Tag Locating), Báo cáo,
## cùng màn chọn phiên kiểm kê (Toàn bộ kho / theo mã hàng) mở bằng phím M.
## Dữ liệu lấy từ `dev` (ScannerDevice).

const W := 360
const H := 720
const BLUE := Color("0b4f9c")
const DARK := Color("12161c")
const PANEL := Color("1c232d")
const TEXT := Color("e8edf3")
const MUTED := Color("8a97a8")
const ACCENT := Color("f5b800")   # vàng, giống màu nhấn trên thân máy
const GOOD := Color("3ccf6e")
const WARN := Color("ff9d2e")
const BAD := Color("ff5a5a")
const LIST_ROWS := 14
const REPORT_ROWS := 11
const REPORT_ROW_H := 26
const MENU_ROWS := 10

var dev  # ScannerDevice
var mono: SystemFont

var _clock: Label
var _batt: Label
var _tabs: Array[Label] = []
var _tab_lines: Array[ColorRect] = []
var _panels: Array[Control] = []
var _status_pill: ColorRect
var _status_text: Label
var _power_label: Label
var _trigger_label: Label

# Kiểm kê
var _unique: Label
var _total: Label
var _rate: Label
var _time: Label
var _rows: Array[Label] = []

# Định vị
var _loc_epc: Label
var _loc_info: Label
var _loc_bar_bg: ColorRect
var _loc_bar: ColorRect
var _loc_pct: Label
var _loc_rssi: Label
var _loc_hint: Label

# Báo cáo
var _rep_summary: Label
var _rep_prog: ColorRect
var _rep_rows: Array[Label] = []
var _rep_sel_bg: ColorRect

# Chọn phiên kiểm kê
var _menu: Control
var _menu_rows: Array[Label] = []
var _menu_counts: Array[Label] = []
var _menu_sel_bg: ColorRect
var _session_label: Label

var _tick := 0.0


func _ready() -> void:
	size = Vector2(W, H)
	mono = SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "Courier New", "monospace"])
	_rect(Vector2.ZERO, Vector2(W, H), DARK)

	# Thanh trạng thái Android
	_rect(Vector2.ZERO, Vector2(W, 22), Color.BLACK)
	_clock = _label("09:41", Vector2(10, 2), 13, TEXT)
	_batt = _label("", Vector2(150, 2), 13, TEXT, 200, HORIZONTAL_ALIGNMENT_RIGHT)

	# Thanh tiêu đề app
	_rect(Vector2(0, 22), Vector2(W, 48), BLUE)
	_label("RFID Inventory", Vector2(14, 33), 20, Color.WHITE)
	_label("UHF", Vector2(290, 36), 14, ACCENT, 56, HORIZONTAL_ALIGNMENT_RIGHT)

	# Tab
	_rect(Vector2(0, 70), Vector2(W, 38), Color("0e3e7a"))
	var names := ["KIỂM KÊ", "ĐỊNH VỊ", "BÁO CÁO"]
	for i in 3:
		var l := _label(names[i], Vector2(i * 120, 79), 14, TEXT, 120, HORIZONTAL_ALIGNMENT_CENTER)
		_tabs.append(l)
		_tab_lines.append(_rect(Vector2(i * 120 + 10, 104), Vector2(100, 4), ACCENT))
		var p := Control.new()
		p.position = Vector2(0, 108)
		p.size = Vector2(W, H - 108 - 74)
		add_child(p)
		_panels.append(p)
	_build_inventory(_panels[0])
	_build_locate(_panels[1])
	_build_report(_panels[2])
	_build_menu()

	# Thanh dưới: công suất, kiểu cò, trạng thái
	_rect(Vector2(0, H - 74), Vector2(W, 74), PANEL)
	_power_label = _label("", Vector2(12, H - 66), 14, TEXT)
	_trigger_label = _label("", Vector2(12, H - 44), 12, MUTED)
	_status_pill = _rect(Vector2(200, H - 62), Vector2(148, 48), MUTED)
	_status_text = _label("", Vector2(200, H - 50), 16, Color.WHITE, 148, HORIZONTAL_ALIGNMENT_CENTER)


func _build_inventory(p: Control) -> void:
	_session_label = _add_to(p, _label("", Vector2(10, 4), 12, ACCENT, 340))
	var y := 24.0
	_unique = _stat_box(p, Vector2(10, y), "Thẻ duy nhất", 34)
	_total = _stat_box(p, Vector2(185, y), "Tổng lượt đọc", 34)
	_rate = _stat_box(p, Vector2(10, y + 86), "Tốc độ (tags/s)", 22)
	_time = _stat_box(p, Vector2(185, y + 86), "Thời gian", 22)
	y += 170
	var hdr := _add_to(p, _label("EPC                       RSSI   SL", Vector2(10, y), 11, MUTED, 340))
	hdr.add_theme_font_override("font", mono)
	_rect(Vector2(10, y + 18), Vector2(340, 1), MUTED, p)
	for i in LIST_ROWS:
		var l := _add_to(p, _label("", Vector2(10, y + 24 + i * 20), 11, TEXT, 345))
		l.add_theme_font_override("font", mono)
		_rows.append(l)


func _build_locate(p: Control) -> void:
	_add_to(p, _label("Mục tiêu", Vector2(14, 12), 13, MUTED))
	_loc_epc = _add_to(p, _label("", Vector2(14, 32), 15, TEXT, 340))
	_loc_epc.add_theme_font_override("font", mono)
	_loc_info = _add_to(p, _label("", Vector2(14, 56), 13, TEXT, 340))
	_loc_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	_loc_info.size.y = 60
	_loc_bar_bg = _rect(Vector2(40, 130), Vector2(280, 300), PANEL, p)
	_loc_bar = _rect(Vector2(40, 430), Vector2(280, 0), GOOD, p)
	_loc_pct = _add_to(p, _label("", Vector2(40, 245), 56, Color.WHITE, 280, HORIZONTAL_ALIGNMENT_CENTER))
	_loc_rssi = _add_to(p, _label("", Vector2(14, 440), 16, TEXT, 332, HORIZONTAL_ALIGNMENT_CENTER))
	_loc_hint = _add_to(p, _label("", Vector2(14, 468), 12, MUTED, 332, HORIZONTAL_ALIGNMENT_CENTER))
	_loc_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	_loc_hint.size.y = 60


func _build_report(p: Control) -> void:
	_rep_summary = _add_to(p, _label("", Vector2(14, 10), 13, TEXT, 332))
	_rep_summary.size.y = 90
	_rect(Vector2(14, 104), Vector2(332, 8), PANEL, p)
	_rep_prog = _rect(Vector2(14, 104), Vector2(0, 8), GOOD, p)
	_add_to(p, _label("Hàng chưa quét (lăn chuột chọn, Enter định vị)", Vector2(14, 120), 11, MUTED, 340))
	_rep_sel_bg = _rect(Vector2(8, 0), Vector2(344, REPORT_ROW_H), Color(1, 1, 1, 0.16), p)
	for i in REPORT_ROWS:
		var l := _add_to(p, _label("", Vector2(12, 142 + i * REPORT_ROW_H), 15, TEXT, 340))
		l.add_theme_font_override("font", mono)
		_rep_rows.append(l)
	_add_to(p, _label("P: nộp báo cáo kiểm kê", Vector2(14, 438), 12, ACCENT, 332, HORIZONTAL_ALIGNMENT_CENTER))


func _build_menu() -> void:
	_menu = Control.new()
	_menu.position = Vector2(0, 70)
	_menu.size = Vector2(W, H - 70 - 74)
	add_child(_menu)
	_rect(Vector2.ZERO, _menu.size, DARK, _menu)
	_rect(Vector2.ZERO, Vector2(W, 38), Color("0e3e7a"), _menu)
	_add_to(_menu, _label("CHỌN PHIÊN KIỂM KÊ", Vector2(0, 9), 14, Color.WHITE, W, HORIZONTAL_ALIGNMENT_CENTER))
	_add_to(_menu, _label("Kiểm kê toàn bộ kho, hoặc chỉ một mã hàng\n(máy chỉ đọc thẻ của mã đã chọn)", Vector2(14, 46), 12, MUTED, 332))
	_menu_sel_bg = _rect(Vector2(8, 0), Vector2(344, 40), Color(1, 1, 1, 0.12), _menu)
	for i in MENU_ROWS:
		var y := 92 + i * 44
		if i == 1:
			_rect(Vector2(14, y - 4), Vector2(332, 1), MUTED, _menu)
		_menu_rows.append(_add_to(_menu, _label("", Vector2(18, y + 8), 15, TEXT, 240)))
		_menu_counts.append(_add_to(_menu, _label("", Vector2(200, y + 10), 13, MUTED, 140, HORIZONTAL_ALIGNMENT_RIGHT)))
	_add_to(_menu, _label("Lăn chuột: chọn   •   Enter: bắt đầu   •   M: đóng", Vector2(0, _menu.size.y - 26), 11, ACCENT, W, HORIZONTAL_ALIGNMENT_CENTER))


func _refresh_menu() -> void:
	var opts: Array = dev.menu_options()
	for i in MENU_ROWS:
		if i < opts.size():
			var o: Dictionary = opts[i]
			var current: bool = dev.db.session_cat == o["cat"]
			_menu_rows[i].text = ("● " if current else "   ") + o["title"]
			_menu_rows[i].add_theme_color_override("font_color", ACCENT if i == 0 else TEXT)
			_menu_counts[i].text = "%d kiện" % o["count"]
		else:
			_menu_rows[i].text = ""
			_menu_counts[i].text = ""
	_menu_sel_bg.position.y = 92 + dev.menu_sel * 44


func _process(delta: float) -> void:
	_tick += delta
	if _tick < 0.1 or dev == null:
		return
	_tick = 0.0
	var t := Time.get_time_dict_from_system()
	_clock.text = "%02d:%02d" % [t.hour, t.minute]
	_batt.text = "RFID %d%%   ▮ %d%%" % [dev.reader_battery, dev.host_battery]

	for i in 3:
		_tabs[i].add_theme_color_override("font_color", Color.WHITE if i == dev.tab else MUTED)
		_tab_lines[i].visible = i == dev.tab
		_panels[i].visible = i == dev.tab and not dev.menu_open
	_menu.visible = dev.menu_open

	_power_label.text = "Công suất: %d dBm  (~%.1f m)" % [dev.reader.power_dbm, dev.reader.max_range()]
	_trigger_label.text = "Cò: %s" % ("Triggerless (T)" if dev.triggerless else "Phần cứng")
	if dev.reader.scanning:
		_status_pill.color = GOOD if dev.tab != 1 else BLUE
		_status_text.text = "ĐANG QUÉT" if dev.tab != 1 else "ĐANG DÒ"
	else:
		_status_pill.color = Color("3a4554")
		_status_text.text = "SẴN SÀNG"

	if dev.menu_open:
		_refresh_menu()
		return
	match dev.tab:
		0: _refresh_inventory()
		1: _refresh_locate()
		2: _refresh_report()


func _refresh_inventory() -> void:
	_session_label.text = "Phiên: %s  (%d / %d)" % [dev.db.session_title(), dev.inv.size(), dev.db.expected.size()]
	_unique.text = str(dev.inv.size())
	_total.text = str(dev.total_reads)
	_rate.text = str(int(dev.reader.read_rate))
	var s := int(dev.scan_time)
	_time.text = "%02d:%02d" % [s / 60, s % 60]
	var recent: Array = dev.recent_reads(LIST_ROWS)
	for i in LIST_ROWS:
		if i < recent.size():
			var idx: int = recent[i]
			var e: Dictionary = dev.inv[idx]
			var tag: Dictionary = dev.db.tags[idx]
			_rows[i].text = "%s %4d %4d" % [tag["epc"], int(e["rssi"]), e["count"]]
			_rows[i].add_theme_color_override("font_color", TEXT)
		else:
			_rows[i].text = ""


func _refresh_locate() -> void:
	var info: Dictionary = dev.locate_info()
	if info.is_empty():
		_loc_epc.text = "—"
		_loc_info.text = "Chưa chọn mục tiêu. Vào tab BÁO CÁO, lăn chuột chọn 1 dòng rồi nhấn Enter."
		_loc_bar.size.y = 0
		_loc_bar.position.y = 430
		_loc_pct.text = ""
		_loc_rssi.text = ""
		_loc_hint.text = ""
		return
	_loc_epc.text = info["epc"]
	_loc_info.text = "%s  •  %s\n%s" % [info["sku"], info["name"], info["where"]]
	var s: float = dev.locate_strength
	var h := 300.0 * s
	_loc_bar.size.y = h
	_loc_bar.position.y = 130 + 300 - h
	_loc_bar.color = BAD.lerp(GOOD, s)
	_loc_pct.text = "%d" % int(round(s * 100))
	_loc_rssi.text = "RSSI: %s" % ("— (không thấy)" if is_nan(dev.locate_rssi) else "%d dBm" % int(dev.locate_rssi))
	if info["confirmed"]:
		_loc_hint.text = "✓ Đã xác nhận vị trí hàng này."
	elif dev.reader.scanning:
		_loc_hint.text = "Bíp càng nhanh, càng to = càng gần. Giảm công suất ([) để dò chính xác hơn. Lại gần (<1,5 m) và nhấn E để xác nhận."
	else:
		_loc_hint.text = "Giữ cò (chuột trái) hoặc bật Triggerless (T) để bắt đầu dò."


func _refresh_report() -> void:
	var r: Dictionary = dev.report_summary()
	_rep_summary.text = "Phiên: %s\nCần kiểm kê: %d kiện\nĐã quét: %d   (%.1f%%)\nChưa quét: %d" % [
		r["title"], r["expected"], r["found"], 100.0 * r["found"] / maxf(1.0, r["expected"]), r["missing"]]
	_rep_prog.size.x = 332.0 * (float(r["found"]) / maxf(1.0, r["expected"]))
	var entries: Array = dev.report_entries()
	var sel: int = dev.report_sel
	var first := clampi(sel - REPORT_ROWS / 2, 0, maxi(0, entries.size() - REPORT_ROWS))
	_rep_sel_bg.visible = false
	for i in REPORT_ROWS:
		var k := first + i
		if k < entries.size():
			var e: Dictionary = entries[k]
			_rep_rows[i].text = "%-9s %-5s %s" % [e["sku"], e["zone"], e["name"]]
			_rep_rows[i].add_theme_color_override("font_color", Color.WHITE if k == sel else TEXT)
			if k == sel:
				_rep_sel_bg.visible = true
				_rep_sel_bg.position.y = 141 + i * REPORT_ROW_H
		else:
			_rep_rows[i].text = ""


# --- tiện ích dựng UI ---

func _rect(pos: Vector2, sz: Vector2, col: Color, parent: Node = self) -> ColorRect:
	var r := ColorRect.new()
	r.position = pos
	r.size = sz
	r.color = col
	parent.add_child(r)
	return r


func _label(txt: String, pos: Vector2, font_size: int, col: Color, width := 0.0,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = txt
	l.position = pos
	if width > 0:
		l.size.x = width
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	add_child(l)
	return l


func _add_to(p: Control, l: Label) -> Label:
	remove_child(l)
	p.add_child(l)
	return l


func _stat_box(p: Control, pos: Vector2, title: String, value_size: int) -> Label:
	_rect(pos, Vector2(165, 78), PANEL, p)
	_add_to(p, _label(title, pos + Vector2(10, 6), 12, MUTED, 150))
	return _add_to(p, _label("0", pos + Vector2(10, 24), value_size, Color.WHITE, 150))
