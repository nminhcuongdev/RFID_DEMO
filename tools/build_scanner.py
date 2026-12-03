# Dựng mô hình máy kiểm kê RFID cầm tay (máy tính di động gắn trên đầu đọc UHF dạng súng)
# rồi xuất ra glTF cho Godot.
#
# Chạy: blender -b --factory-startup --python tools/build_scanner.py -- game/assets/scanner.glb [preview.png]
#
# Quy ước (Blender): đơn vị mét, +Y = hướng anten (phía trước), +Z = lên trên.
# Kích thước tham khảo từ brochure:
#   - Máy tính di động RS36: 165 x 78.6 x 37.2 mm, màn hình 5.5" 18:9 (~68 x 136 mm)
#   - Đầu đọc UHF gắn máy: 199.4 x 92.8 x 186.3 mm, tay cầm kiểu súng, cò vàng, anten phân cực tròn phía trước
# Tên object quan trọng cho Godot: "Screen" (gắn texture giao diện app), "LED" (đèn báo).
import math
import sys

import bmesh
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else "scanner.glb"
PREVIEW = argv[1] if len(argv) > 1 else None

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


# ------------------------------------------------------------------ vật liệu
def mat(name, color, rough=0.5, metal=0.0, emit=None, clearcoat=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1.0)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    if clearcoat:
        p.inputs["Coat Weight"].default_value = clearcoat
    if emit:
        p.inputs["Emission Color"].default_value = (*emit, 1.0)
        p.inputs["Emission Strength"].default_value = 2.0
    return m


M = {
    "housing": mat("Housing", (0.018, 0.019, 0.021), 0.42),          # nhựa đen bóng mờ
    "rubber": mat("Rubber", (0.010, 0.010, 0.011), 0.85),            # cao su tay cầm
    "sled": mat("SledPlastic", (0.030, 0.032, 0.036), 0.55),         # nhựa xám than đầu đọc
    "antenna": mat("AntennaCover", (0.045, 0.047, 0.052), 0.62),     # nắp anten
    "yellow": mat("SafetyYellow", (0.90, 0.56, 0.02), 0.38),         # phím / cò vàng
    "glass": mat("CoverGlass", (0.004, 0.004, 0.005), 0.04, clearcoat=1.0),
    "screen": mat("ScreenPanel", (0.02, 0.03, 0.05), 0.2),           # Godot thay bằng giao diện app
    "window": mat("ScanWindow", (0.02, 0.025, 0.03), 0.05, 0.3),
    "metal": mat("Contacts", (0.75, 0.62, 0.30), 0.3, 1.0),          # chân tiếp xúc mạ vàng
    "led": mat("LEDLens", (0.2, 0.2, 0.2), 0.1, emit=(0.0, 0.0, 0.0)),
    "label": mat("LabelGrey", (0.22, 0.23, 0.25), 0.6),
}

col = bpy.data.collections.new("Scanner")
scene.collection.children.link(col)


def finish(obj, material, bevel=0.0, segs=3, subsurf=0, smooth=True):
    """Gắn vật liệu + modifier bo góc, làm mượt."""
    obj.data.materials.append(material)
    if bevel > 0:
        b = obj.modifiers.new("Bevel", "BEVEL")
        b.width = bevel
        b.segments = segs
        b.limit_method = "ANGLE"
        b.angle_limit = math.radians(40)
        b.harden_normals = subsurf == 0
    if subsurf:
        s = obj.modifiers.new("Subsurf", "SUBSURF")
        s.levels = subsurf
        s.render_levels = subsurf
    if smooth:
        for poly in obj.data.polygons:
            poly.use_smooth = True
        if subsurf == 0:
            obj.modifiers.new("WN", "WEIGHTED_NORMAL").keep_sharp = True
    return obj


def new_obj(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    col.objects.link(o)
    return o


def box(name, size, loc, material, bevel=0.0, segs=3, rot=(0, 0, 0), subsurf=0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    o = new_obj(name, bm)
    o.location = loc
    o.rotation_euler = [math.radians(a) for a in rot]
    return finish(o, material, bevel, segs, subsurf)


def cyl(name, r, depth, loc, material, rot=(0, 0, 0), verts=24, bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=verts, radius1=r, radius2=r, depth=depth)
    o = new_obj(name, bm)
    o.location = loc
    o.rotation_euler = [math.radians(a) for a in rot]
    return finish(o, material, bevel, 2)


def profile_extrude(name, pts_yz, width, material, bevel=0.0, subsurf=0, x=0.0):
    """Đùn một biên dạng (toạ độ Y,Z) theo trục X (bề rộng)."""
    bm = bmesh.new()
    vs = [bm.verts.new((x - width / 2, y, z)) for y, z in pts_yz]
    face = bm.faces.new(vs)
    bmesh.ops.recalc_face_normals(bm, faces=[face])
    ext = bmesh.ops.extrude_face_region(bm, geom=[face])
    moved = [e for e in ext["geom"] if isinstance(e, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=(width, 0, 0), verts=moved)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj(name, bm)
    return finish(o, material, bevel, 3, subsurf)


# ------------------------------------------------------------------ máy tính di động (RS36)
PH_W, PH_L, PH_T = 0.0786, 0.165, 0.026      # thân máy (phần lắp vào đế dày thêm)
PH_Z = 0.046                                  # tâm thân máy
PH_TOP = PH_Z + PH_T / 2

box("PhoneBody", (PH_W, PH_L, PH_T), (0, 0, PH_Z), M["housing"], bevel=0.009, segs=5)
# viền cao su dày ở 4 góc (chống sốc khi rơi 1.2 m)
for sx in (-1, 1):
    for sy in (-1, 1):
        box(f"Bumper_{sx}_{sy}", (0.016, 0.022, PH_T + 0.003),
            (sx * (PH_W / 2 - 0.006), sy * (PH_L / 2 - 0.009), PH_Z), M["rubber"], bevel=0.0065, segs=4)
# kính mặt trước + màn hình
box("CoverGlass", (PH_W - 0.0075, PH_L - 0.009, 0.0016), (0, 0, PH_TOP + 0.0002), M["glass"], bevel=0.006, segs=4)
bpy.ops.mesh.primitive_plane_add(size=1.0, location=(0, -0.003, PH_TOP + 0.0011))
scr = bpy.context.active_object
scr.name = "Screen"
scr.scale = (0.068, 0.136, 1.0)
bpy.ops.object.transform_apply(scale=True)
for c in scr.users_collection:
    c.objects.unlink(scr)
col.objects.link(scr)
scr.data.materials.append(M["screen"])
# loa thoại, camera trước, đèn LED (đầu máy hướng về phía anten)
box("Earpiece", (0.016, 0.0018, 0.0006), (0, PH_L / 2 - 0.0075, PH_TOP + 0.0011), M["label"], bevel=0.0008)
cyl("FrontCam", 0.0017, 0.0006, (-0.014, PH_L / 2 - 0.0075, PH_TOP + 0.0011), M["window"])
box("LED", (0.006, 0.0022, 0.0006), (0.016, PH_L / 2 - 0.0075, PH_TOP + 0.0011), M["led"], bevel=0.0008)
box("LED2", (0.004, 0.0022, 0.0006), (0.024, PH_L / 2 - 0.0075, PH_TOP + 0.0011), M["led"], bevel=0.0008)
# cửa sổ đầu đọc mã vạch ở cạnh trên
box("ScanWindow", (0.032, 0.002, 0.011), (0, PH_L / 2 + 0.0002, PH_Z + 0.002), M["window"], bevel=0.0015)
# phím cò hai bên (màu vàng) + phím âm lượng + phím nguồn
for sx in (-1, 1):
    box(f"SideTrigger_{sx}", (0.0035, 0.026, 0.0085), (sx * (PH_W / 2 + 0.0008), 0.012, PH_Z + 0.002),
        M["yellow"], bevel=0.0016, segs=3)
box("VolumeKey", (0.003, 0.022, 0.006), (-(PH_W / 2 + 0.0006), 0.05, PH_Z + 0.003), M["housing"], bevel=0.0013)
box("PowerKey", (0.003, 0.012, 0.006), ((PH_W / 2 + 0.0006), 0.052, PH_Z + 0.003), M["housing"], bevel=0.0013)
# phím chức năng vàng ở đáy mặt trước
box("ProgKey", (0.02, 0.0045, 0.0008), (0, -PH_L / 2 + 0.0055, PH_TOP + 0.0009), M["yellow"], bevel=0.0012)

# viền vàng dọc hai cạnh máy + góc cao su vàng phía đuôi (theo ảnh thật)
for sx in (-1, 1):
    box(f"YellowEdge_{sx}", (0.0022, 0.118, 0.0035), (sx * (PH_W / 2 + 0.0002), -0.012, PH_TOP - 0.003),
        M["yellow"], bevel=0.001)
    box(f"RearCorner_{sx}", (0.017, 0.023, PH_T + 0.0035), (sx * (PH_W / 2 - 0.0055), -PH_L / 2 + 0.009, PH_Z),
        M["yellow"], bevel=0.0065, segs=4)

# ------------------------------------------------------------------ đầu đọc UHF (dạng súng)
SLED_TOP = PH_Z - PH_T / 2      # mặt dưới máy tính nằm trên đế

# Đế ôm máy: mỏng, bám theo đáy máy, hai má ôm lên cạnh
box("Cradle", (0.084, 0.15, 0.012), (0, 0.004, SLED_TOP - 0.005), M["sled"], bevel=0.0055, segs=4)
for sx in (-1, 1):
    box(f"ClampRail_{sx}", (0.005, 0.13, 0.017), (sx * 0.0418, 0.004, SLED_TOP + 0.003),
        M["sled"], bevel=0.002, segs=3)
    # khe thoát/ốc nhỏ trên má đế (như ảnh)
    box(f"SideSlot_{sx}", (0.001, 0.006, 0.0018), (sx * 0.0442, -0.03, SLED_TOP + 0.002), M["housing"])
    box(f"SideSlot2_{sx}", (0.001, 0.006, 0.0018), (sx * 0.0442, 0.025, SLED_TOP - 0.006), M["housing"])
# Mũi đế ôm quanh đầu máy (chỗ cửa sổ quét mã vạch)
for sx in (-1, 1):
    box(f"NoseCheek_{sx}", (0.012, 0.022, 0.03), (sx * 0.036, PH_L / 2 + 0.006, PH_Z - 0.002),
        M["sled"], bevel=0.005, segs=3)
box("NoseBottom", (0.084, 0.024, 0.012), (0, PH_L / 2 + 0.006, SLED_TOP - 0.003), M["sled"], bevel=0.005, segs=3)

# Thân dưới: dày dần về phía trước, nơi gắn anten và tay cầm
body_profile = [(-0.072, SLED_TOP - 0.004), (0.094, SLED_TOP - 0.004), (0.094, SLED_TOP - 0.036),
                (0.06, SLED_TOP - 0.05), (0.02, SLED_TOP - 0.05), (-0.03, SLED_TOP - 0.032),
                (-0.072, SLED_TOP - 0.018)]
profile_extrude("ReaderBody", body_profile, 0.07, M["sled"], bevel=0.013)

# ------------------------------------------------------------------ tấm anten phía trước (treo xuống)
# Tấm phẳng rộng bằng máy, cạnh trên ngang đáy máy, chìa xuống dưới phía trước cò.
ANT_W, ANT_T, ANT_H = 0.094, 0.032, 0.108
ant = box("AntennaHousing", (ANT_W, ANT_T, ANT_H), (0, 0.104, SLED_TOP - 0.046), M["antenna"],
          bevel=0.009, segs=4, rot=(-6, 0, 0))


def ant_part(name, size, local, material, bevel, kind="box"):
    if kind == "cyl":
        o = cyl(name, size[0], size[1], (0, 0, 0), material, rot=(90, 0, 0), verts=16)
    else:
        o = box(name, size, (0, 0, 0), material, bevel=bevel, segs=3)
    o.parent = ant
    o.location = local
    return o


# mặt trước phẳng hơi gồ, 4 lỗ ốc ở góc, chân đỡ nhỏ ở đáy, nhãn nhỏ (không logo)
ant_part("AntennaFace", (ANT_W - 0.008, 0.002, ANT_H - 0.01), (0, ANT_T / 2 + 0.0004, 0), M["antenna"], 0.007)
for i, (x, z) in enumerate(((-0.034, 0.043), (0.034, 0.043), (-0.034, -0.043), (0.034, -0.043))):
    ant_part(f"ScrewHole_{i}", (0.0042, 0.003), (x, ANT_T / 2 + 0.0008, z), M["housing"], 0, "cyl")
for sx in (-1, 1):
    ant_part(f"AntennaFoot_{sx}", (0.012, 0.012, 0.006), (sx * 0.036, 0.004, -ANT_H / 2 - 0.002), M["housing"], 0.002)
# cổ nối anten với thân
box("AntennaNeck", (0.06, 0.03, 0.03), (0, 0.084, SLED_TOP - 0.022), M["sled"], bevel=0.008, segs=3)

# ------------------------------------------------------------------ tay cầm kiểu súng
# Thon, nghiêng ra sau, đáy loe (chặn tay) - liền khối, không có đế pin rời.
GRIP_TILT = -16
grip_profile = [(0.026, 0.0), (0.022, -0.04), (0.019, -0.085), (0.021, -0.11), (0.034, -0.13),
                (0.044, -0.145), (0.04, -0.156), (-0.03, -0.156), (-0.037, -0.148), (-0.033, -0.12),
                (-0.028, -0.07), (-0.03, -0.02), (-0.034, 0.0)]
grip = profile_extrude("Grip", grip_profile, 0.04, M["rubber"], subsurf=2)
grip.location = (0, 0.012, SLED_TOP - 0.036)
grip.rotation_euler = (math.radians(GRIP_TILT), 0, 0)

# ------------------------------------------------------------------ cò bóp (vàng, dài, cong)
trig_profile = [(0.004, 0.0), (0.014, -0.006), (0.017, -0.02), (0.014, -0.036), (0.007, -0.048),
                (-0.002, -0.052), (-0.002, -0.044), (0.004, -0.034), (0.006, -0.02), (0.002, -0.008),
                (-0.006, 0.0)]
trig = profile_extrude("Trigger", trig_profile, 0.017, M["yellow"], subsurf=1)
trig.location = (0, 0.048, SLED_TOP - 0.044)
trig.rotation_euler = (math.radians(-6), 0, 0)

# ------------------------------------------------------------------ áp dụng modifier & xuất
for o in col.objects:
    o.select_set(True)
bpy.context.view_layer.objects.active = col.objects[0]

bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_apply=True,
                          use_selection=False, export_yup=True)
print("EXPORTED", OUT, "objects:", len(col.objects))

# ------------------------------------------------------------------ ảnh xem trước (tuỳ chọn)
if PREVIEW:
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.58, 0.62, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.25
    scene.world = world
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = 50
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    for loc, e in (((0.4, -0.3, 0.6), 60), ((-0.5, 0.4, 0.3), 25), ((0.1, 0.6, -0.2), 10)):
        ld = bpy.data.lights.new("L", "AREA")
        ld.energy = e
        ld.size = 0.5
        lo = bpy.data.objects.new("L", ld)
        lo.location = loc
        lo.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lo)
    scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in [
        e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE"
    scene.render.resolution_x = 1200
    scene.render.resolution_y = 900
    for tag, loc in (("a", (0.48, 0.42, 0.2)), ("b", (0.62, -0.05, -0.02)), ("c", (-0.25, -0.45, 0.42)),
                     ("d", (-0.5, 0.36, 0.02))):
        cam.location = loc
        d = Vector((0, 0.015, -0.03)) - cam.location
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = PREVIEW.replace(".png", f"_{tag}.png")
        bpy.ops.render.render(write_still=True)
    print("PREVIEW", PREVIEW)
