# Chạy: blender -b warehouse6.blend --python tools/export_glb.py -- <output.glb>
# In ra danh sách object rồi xuất toàn cảnh sang glTF binary cho Godot.
import sys
import bpy

out = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "warehouse6.glb"

print("=== OBJECTS ===")
for o in bpy.context.scene.objects:
    dims = tuple(round(d, 2) for d in o.dimensions)
    loc = tuple(round(v, 2) for v in o.matrix_world.translation)
    print(f"{o.type:8} {o.name:40} loc={loc} dims={dims} hidden={o.hide_render}")
print("unit scale:", bpy.context.scene.unit_settings.scale_length)

bpy.ops.export_scene.gltf(
    filepath=out,
    export_format="GLB",
    use_visible=True,
    export_apply=True,          # áp dụng modifier
    export_cameras=True,
    export_lights=True,
    export_extras=True,
    export_yup=True,
)
print("EXPORTED", out)

# --- Vị trí bóng đèn: mỗi cụm mặt dùng vật liệu phát sáng (Emission) là 1 bóng.
# Ghi ra lamps.json cạnh file .glb, theo hệ toạ độ Godot (Y lên): (x, z, -y).
import json, os, bmesh

def is_emissive(mat):
    if not mat or not mat.use_nodes:
        return False
    for n in mat.node_tree.nodes:
        if n.type == "EMISSION":
            return True
    return False

lamps = []
for o in bpy.context.scene.objects:
    if o.type != "MESH" or o.hide_render:
        continue
    emissive = {i for i, m in enumerate(o.data.materials) if is_emissive(m)}
    if not emissive:
        continue
    bm = bmesh.new()
    bm.from_mesh(o.data)
    seen = set()
    for f in bm.faces:
        if f.index in seen or f.material_index not in emissive:
            continue
        stack, pts = [f], []
        seen.add(f.index)
        while stack:  # gom các mặt phát sáng nối liền nhau
            x = stack.pop()
            pts += [o.matrix_world @ v.co for v in x.verts]
            for e in x.edges:
                for g in e.link_faces:
                    if g.index not in seen and g.material_index in emissive:
                        seen.add(g.index)
                        stack.append(g)
        c = sum(pts, pts[0] * 0) / len(pts)
        lamps.append({"object": o.name, "pos": [round(c.x, 3), round(c.z, 3), round(-c.y, 3)]})
    bm.free()

lamp_file = os.path.join(os.path.dirname(out), "lamps.json")
with open(lamp_file, "w", encoding="utf-8") as fh:
    json.dump(lamps, fh, indent=1, ensure_ascii=False)
print("LAMPS", len(lamps), "->", lamp_file)

# --- Vị trí từng kiện hàng để gắn thẻ RFID -> tags.json
# Mỗi object gom nhiều kiện hàng; tách theo "đảo" (nhóm đỉnh nối liền nhau).
# Đảo đủ lớn = 1 kiện; đảo nhỏ (băng keo, nắp, chi tiết) gộp vào kiện chứa nó.
TAGGABLE = {
    "09. kardus": "carton",
    "10. bungkus": "sack",
    "11. bungkus plastik": "wrapped",
    "12. botol": "jerrycan",
    "13. gentong": "drum",
    "14. gas": "cylinder",
    "16. kyu 2": "timber",
    "17. box kayu": "crate",
}
MIN_DIM = 0.08   # m: cạnh nhỏ nhất của 1 kiện
MAX_DIM = 2.0


def islands_of(o):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.verts.ensure_lookup_table()
    seen, result = set(), []
    mw = o.matrix_world
    for v in bm.verts:
        if v.index in seen:
            continue
        stack, mn, mx = [v], [1e9] * 3, [-1e9] * 3
        seen.add(v.index)
        while stack:
            x = stack.pop()
            p = mw @ x.co
            for i in range(3):
                mn[i] = min(mn[i], p[i]); mx[i] = max(mx[i], p[i])
            for e in x.link_edges:
                y = e.other_vert(x)
                if y.index not in seen:
                    seen.add(y.index); stack.append(y)
        result.append((mn, mx))
    bm.free()
    return result


def contains(box, p, pad=0.02):
    return all(box[0][i] - pad <= p[i] <= box[1][i] + pad for i in range(3))


tags = []
for name, cat in TAGGABLE.items():
    o = bpy.data.objects.get(name)
    if not o:
        continue
    isl = islands_of(o)
    big = [b for b in isl if all(MIN_DIM <= b[1][i] - b[0][i] <= MAX_DIM for i in range(3))]
    # lớn trước; bỏ đảo lớn nằm trong đảo lớn khác (vỏ trong/ngoài, nắp)
    big.sort(key=lambda b: -(b[1][0]-b[0][0]) * (b[1][1]-b[0][1]) * (b[1][2]-b[0][2]))
    def vol(b):
        return (b[1][0]-b[0][0]) * (b[1][1]-b[0][1]) * (b[1][2]-b[0][2])

    def is_part_of(b, k):
        # nằm hẳn trong k, hoặc là chi tiết nhỏ (nắp, van) chồng sát ngay trên/dưới k
        c = [(b[0][i] + b[1][i]) / 2 for i in range(3)]
        if contains(k, c, 0.0):
            return True
        if vol(b) > 0.35 * vol(k):
            return False
        inside_xy = all(k[0][i] <= c[i] <= k[1][i] for i in range(2))
        gap = max(b[0][2] - k[1][2], k[0][2] - b[1][2])
        return inside_xy and gap < 0.03

    kept = []
    for b in big:
        if not any(is_part_of(b, k) for k in kept):
            kept.append(b)
    for b in kept:
        c = [(b[0][i] + b[1][i]) / 2 for i in range(3)]
        s = [b[1][i] - b[0][i] for i in range(3)]
        tags.append({
            "cat": cat,
            "pos": [round(c[0], 3), round(c[2], 3), round(-c[1], 3)],
            "size": [round(s[0], 3), round(s[2], 3), round(s[1], 3)],
        })
    print("TAGS", name, len(kept))

tag_file = os.path.join(os.path.dirname(out), "tags.json")
with open(tag_file, "w", encoding="utf-8") as fh:
    json.dump(tags, fh, separators=(",", ":"))
print("TAGS total", len(tags), "->", tag_file)
