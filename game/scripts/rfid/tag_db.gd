class_name TagDB
extends Node
## Cơ sở dữ liệu thẻ RFID: thẻ vật lý (gắn trên kiện hàng, đọc từ tags.json)
## và danh sách cần kiểm kê của phiên hiện tại (expected).
##
## Hai loại phiên kiểm kê:
##   - Toàn bộ kho  (session_cat = "")   : danh sách = mọi thẻ trong kho
##   - Theo mã hàng (session_cat = "jerrycan"...) : danh sách = các thẻ thuộc mã đó;
##     đầu đọc chỉ đọc thẻ thuộc mã này (lọc EPC theo mã hàng, giống lệnh Select).

const TAGS_PATH := "res://assets/tags.json"

const CATEGORIES := {
	"carton":   {"name": "Thùng carton",     "sku": "CTN"},
	"sack":     {"name": "Bao vải",          "sku": "SCK"},
	"wrapped":  {"name": "Kiện bọc nilon",   "sku": "WRP"},
	"jerrycan": {"name": "Can nhựa",         "sku": "JCN"},
	"drum":     {"name": "Thùng phuy",       "sku": "DRM"},
	"cylinder": {"name": "Bình khí",         "sku": "CYL"},
	"timber":   {"name": "Bó gỗ",            "sku": "TMB"},
	"crate":    {"name": "Thùng gỗ",         "sku": "CRT"},
}
const COMPANY_PREFIX := 0x0A5C31

## Thẻ vật lý. Mỗi phần tử: {epc, cat, name, sku, pos: Vector3, size: Vector3,
##   zone: String, expected: bool (thuộc phiên kiểm kê hiện tại)}
var tags: Array[Dictionary] = []
## Toạ độ thẻ, song song với `tags` (để duyệt nhanh).
var positions := PackedVector3Array()
## Danh sách cần kiểm kê: {epc, name, sku, zone, tag: int (chỉ số thẻ vật lý)}
var expected: Array[Dictionary] = []
var epc_to_tag := {}
var epc_to_expected := {}
## Mã hàng của phiên hiện tại ("" = toàn bộ kho).
var session_cat := ""
## Chỉ số thẻ thuộc phiên hiện tại (đầu đọc chỉ đọc các thẻ này).
var session_tags: Array = []

var _bounds := AABB()


func load_tags() -> bool:
	var f := FileAccess.open(TAGS_PATH, FileAccess.READ)
	if f == null:
		push_error("Không có %s" % TAGS_PATH)
		return false
	var data: Array = JSON.parse_string(f.get_as_text())
	var serial_by_cat := {}
	for item in data:
		var cat: String = item["cat"]
		var p: Array = item["pos"]
		var s: Array = item["size"]
		var serial: int = serial_by_cat.get(cat, 0) + 1
		serial_by_cat[cat] = serial
		var cat_idx := CATEGORIES.keys().find(cat)
		var info: Dictionary = CATEGORIES.get(cat, {"name": cat, "sku": "UNK"})
		var pos := Vector3(p[0], p[1], p[2])
		tags.append({
			"epc": make_epc(cat_idx + 1, serial),
			"cat": cat,
			"name": info["name"],
			"sku": "%s-%04d" % [info["sku"], serial],
			"pos": pos,
			"size": Vector3(s[0], s[1], s[2]),
			"zone": "",
			"expected": true,
		})
		positions.append(pos)
		_bounds = AABB(pos, Vector3.ZERO) if tags.size() == 1 else _bounds.expand(pos)
	for i in tags.size():
		tags[i]["zone"] = zone_of(tags[i]["pos"])
		epc_to_tag[tags[i]["epc"]] = i
	return true


## EPC 96-bit (24 ký tự hex), dạng giống SGTIN-96: header 30, mã công ty, loại hàng, số serial.
static func make_epc(item_ref: int, serial: int) -> String:
	return "3034%06X%04X%010X" % [COMPANY_PREFIX, item_ref, serial]


## Khu vực trong kho: cột chữ cái theo trục X, hàng số theo trục Z (ô ~4 m).
func zone_of(p: Vector3) -> String:
	var col := int(floor((p.x - _bounds.position.x) / 4.0))
	var row := int(floor((p.z - _bounds.position.z) / 4.0)) + 1
	return "%s-%02d" % [char(65 + clampi(col, 0, 25)), row]


## Danh sách mã hàng có trong kho: [{cat, sku, name, count}], theo thứ tự CATEGORIES.
func products() -> Array:
	var counts := {}
	for t in tags:
		counts[t["cat"]] = counts.get(t["cat"], 0) + 1
	var out := []
	for cat in CATEGORIES:
		if counts.has(cat):
			out.append({"cat": cat, "sku": CATEGORIES[cat]["sku"], "name": CATEGORIES[cat]["name"],
					"count": counts[cat]})
	return out


## Tên phiên kiểm kê để hiển thị.
func session_title() -> String:
	if session_cat == "":
		return "Toàn bộ kho"
	return "Mã %s – %s" % [CATEGORIES[session_cat]["sku"], CATEGORIES[session_cat]["name"]]


## Tạo phiên kiểm kê: cat = "" là toàn bộ kho, ngược lại là một mã hàng trong CATEGORIES.
func setup_session(cat: String) -> void:
	session_cat = cat
	expected.clear()
	epc_to_expected.clear()
	session_tags.clear()
	for i in tags.size():
		var t := tags[i]
		t["expected"] = cat == "" or t["cat"] == cat
		if t["expected"]:
			session_tags.append(i)
			_add_expected(t["epc"], t["name"], t["sku"], t["zone"], i)


func _add_expected(epc: String, nm: String, sku: String, zone: String, tag_idx: int) -> void:
	epc_to_expected[epc] = expected.size()
	expected.append({"epc": epc, "name": nm, "sku": sku, "zone": zone, "tag": tag_idx})
