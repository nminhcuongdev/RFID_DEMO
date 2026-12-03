class_name TagDB
extends Node
## Cơ sở dữ liệu thẻ RFID: thẻ vật lý (gắn trên kiện hàng, đọc từ tags.json)
## và danh sách kiểm kê "trên hệ thống" (expected) cho nhiệm vụ.
##
## Nhiệm vụ: danh sách hệ thống = thẻ vật lý
##   - EXTRA_COUNT kiện có trong kho nhưng KHÔNG có trong danh sách (hàng thừa)
##   + MISSING_COUNT mục có trong danh sách nhưng KHÔNG có trong kho (hàng thiếu)

const TAGS_PATH := "res://assets/tags.json"
const EXTRA_COUNT := 6
const MISSING_COUNT := 8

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
##   zone: String, expected: bool}
var tags: Array[Dictionary] = []
## Toạ độ thẻ, song song với `tags` (để duyệt nhanh).
var positions := PackedVector3Array()
## Danh sách hệ thống: {epc, name, sku, zone, tag: int (chỉ số thẻ vật lý, -1 nếu không tồn tại)}
var expected: Array[Dictionary] = []
var epc_to_tag := {}
var epc_to_expected := {}
## Chỉ số các thẻ hàng thừa (có trong kho, không có trong danh sách).
var extra_tags: Array[int] = []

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


func setup_mission(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	expected.clear()
	epc_to_expected.clear()
	extra_tags.clear()

	var pool := range(tags.size())
	for i in EXTRA_COUNT:
		var k := rng.randi_range(0, pool.size() - 1)
		extra_tags.append(pool[k])
		pool.remove_at(k)
	for i in tags.size():
		var t := tags[i]
		t["expected"] = not extra_tags.has(i)
		if t["expected"]:
			_add_expected(t["epc"], t["name"], t["sku"], t["zone"], i)

	# Hàng thiếu: có trên hệ thống, không có thẻ nào trong kho.
	var cats := CATEGORIES.keys()
	for i in MISSING_COUNT:
		var cat: String = cats[rng.randi_range(0, cats.size() - 1)]
		var info: Dictionary = CATEGORIES[cat]
		var serial := 9000 + i
		var fake_pos := tags[rng.randi_range(0, tags.size() - 1)]["pos"] as Vector3
		_add_expected(make_epc(cats.find(cat) + 1, serial), info["name"],
				"%s-%04d" % [info["sku"], serial], zone_of(fake_pos), -1)


func _add_expected(epc: String, nm: String, sku: String, zone: String, tag_idx: int) -> void:
	epc_to_expected[epc] = expected.size()
	expected.append({"epc": epc, "name": nm, "sku": sku, "zone": zone, "tag": tag_idx})
