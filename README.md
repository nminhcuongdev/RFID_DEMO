# Warehouse RFID Simulator

Game mô phỏng góc nhìn thứ nhất: đi trong một nhà kho 3D và **kiểm kê hàng bằng máy quét UHF RFID cầm tay**. Máy quét được mô phỏng theo máy tính di động CipherLab RS36 gắn đầu đọc UHF RFID dạng súng.

- Nhà kho dựng sẵn trong Blender (`warehouse6.blend`), khoảng 17 × 31 m, có 1.610 kiện hàng gắn thẻ RFID.
- Máy quét có màn hình chạy app với 3 tab **Kiểm kê / Định vị / Báo cáo**, đèn LED và còi bíp.
- Sóng RFID được mô phỏng theo thông số trong brochure của hãng:
  - Công suất 5–30 dBm, tầm đọc 8+ m.
  - Tốc độ đọc tối đa 900 thẻ/giây.
  - Vùng đọc hình nón theo hướng máy.
  - Kệ sắt và thùng hàng làm sóng yếu đi, tường chặn sóng.
- Hai loại phiên kiểm kê: **toàn bộ kho**, hoặc **theo mã sản phẩm** (máy chỉ đọc thẻ của mã đã chọn). Báo cáo cho biết đã quét / chưa quét, và có thể định vị từng kiện chưa quét.

> Đây là bản demo, chỉ chạy được trên Windows và mới thử trên Godot 4.7.2.

---

## 1. Yêu cầu

| Thành phần | Phiên bản | Bắt buộc? |
|---|---|---|
| Windows 10/11 64-bit | | Có |
| Card đồ hoạ hỗ trợ Vulkan | (đã chạy thử trên RTX 3060) | Có |
| [Git](https://git-scm.com/) + [Git LFS](https://git-lfs.com/) | Git LFS 3.x | Có (để tải file mô hình) |
| [Godot Engine](https://godotengine.org/) | 4.7.x, bản thường (không phải .NET) | Có |
| [Blender](https://www.blender.org/) | 5.3 | Chỉ khi muốn sửa nhà kho hoặc máy quét |

Cài nhanh bằng `winget` (mở PowerShell):

```powershell
winget install Git.Git
```
```powershell
winget install GitHub.GitLFS
```
```powershell
winget install GodotEngine.GodotEngine
```
```powershell
winget install BlenderFoundation.Blender
```

(Lệnh cài Blender là tuỳ chọn.)

---

## 2. Tải mã nguồn

Repo lưu các file lớn (`.blend`, `.glb`, khoảng 237 MB) bằng **Git LFS**, nên phải bật LFS **trước** khi clone:

```powershell
git lfs install
```
```powershell
git clone https://github.com/nminhcuongdev/RFID_DEMO.git
```

Kiểm tra LFS đã tải đủ chưa: file `game/assets/warehouse6.glb` phải nặng khoảng **96 MB**. Nếu nó chỉ nặng vài trăm byte (file trỏ LFS), chạy lệnh sau trong thư mục repo:

```powershell
git lfs pull
```

> Tải repo dạng ZIP từ GitHub sẽ **không** kèm file LFS, nên game sẽ không mở được nhà kho. Hãy dùng `git clone`.

---

## 3. Chạy game

**Cách 1:** nhấp đúp **`run_game.bat`**. File này tự tìm Godot theo thứ tự:
1. biến môi trường `GODOT`;
2. lệnh `godot` trong PATH;
3. bản cài bằng winget.

Nếu không tìm thấy, đặt đường dẫn Godot rồi chạy lại:

```powershell
$env:GODOT = "C:\duong-dan\Godot_v4.7.2-stable_win64.exe"; .\run_game.bat
```

**Cách 2:** mở Godot, chọn **Import**, trỏ tới `game/project.godot`, bấm **Import & Edit**, rồi nhấn **F5**.

> Lần mở đầu tiên, Godot cần import nhà kho (tạo thư mục `game/.godot/`) nên có thể mất vài phút. Những lần sau mở nhanh hơn.

---

## 4. Cách chơi

### Di chuyển
| Phím | Chức năng |
|---|---|
| W A S D / phím mũi tên | Di chuyển |
| Chuột | Nhìn xung quanh |
| Shift | Chạy |
| Space | Nhảy |
| Ctrl hoặc C | Ngồi |
| F | Bật/tắt bay xuyên tường (Q/E: xuống/lên) |
| L | Bật/tắt đèn trong kho |
| Esc / click chuột | Thả chuột / bắt lại chuột |
| F1 | Ẩn/hiện bảng hướng dẫn |

### Máy quét RFID
| Phím | Chức năng |
|---|---|
| Giữ **chuột trái** | Bóp cò, quét thẻ |
| M | Mở/đóng màn **chọn phiên kiểm kê** (lăn chuột chọn, Enter bắt đầu) |
| T | **Triggerless**: quét liên tục, không cần giữ cò |
| 1 / 2 / 3 | Tab **Kiểm kê** / **Định vị** / **Báo cáo** |
| [ / ] | Giảm / tăng công suất RF (5–30 dBm) |
| Tab | Đưa máy lên gần để đọc màn hình |
| Lăn chuột + Enter | Ở tab Báo cáo: chọn một dòng rồi chuyển sang định vị |
| E | Xác nhận đã tìm thấy món hàng đang định vị (đứng cách dưới 1,5 m), tính là đã quét |
| R | Xoá dữ liệu kiểm kê |
| H | Bật/tắt hiệu ứng chấm sáng trên kiện hàng vừa được đọc |
| P | Nộp báo cáo kiểm kê / đóng bảng kết quả |

### Phiên kiểm kê
Khi vào game, màn hình máy quét hiện **CHỌN PHIÊN KIỂM KÊ** (mở lại bất cứ lúc nào bằng phím **M**). Lăn chuột chọn rồi nhấn **Enter**:
- **Toàn bộ kho**: cần quét hết 1.610 kiện trong kho.
- **Theo mã sản phẩm**: chọn một mã (CTN Thùng carton, SCK Bao vải, WRP Kiện bọc nilon, JCN Can nhựa, DRM Thùng phuy, CYL Bình khí, TMB Bó gỗ, CRT Thùng gỗ). Máy chỉ đọc thẻ thuộc mã đó (lọc EPC theo mã hàng), các kiện khác bị bỏ qua.

Các bước chơi:
1. Đi dọc các lối kho, giữ cò (hoặc bật Triggerless) để quét.
2. Mở tab **Báo cáo** (phím 3) để xem các kiện **chưa quét**, sắp theo khu. Lăn chuột chọn một dòng, nhấn **Enter** để chuyển sang định vị.
3. Ở tab **Định vị**: giữ cò rồi đi theo tiếng bíp (càng nhanh, càng to là càng gần). Giảm công suất `[` để dò chính xác hơn. Đứng sát món hàng, nhấn **E** để xác nhận đã tìm thấy.
4. Nhấn **P** để nộp báo cáo: số đã quét / chưa quét, các khu còn sót nhiều nhất, và **độ phủ kiểm kê** (%).

---

## 5. Cấu trúc thư mục

```
├── warehouse6.blend          # Nhà kho gốc (Blender, LFS)
├── run_game.bat              # Chạy game
├── tools/
│   ├── export_glb.py         # Xuất nhà kho -> warehouse6.glb + lamps.json + tags.json
│   └── build_scanner.py      # Dựng mô hình máy quét bằng script -> scanner.glb
└── game/                     # Project Godot 4
    ├── project.godot
    ├── assets/               # warehouse6.glb, scanner.glb (LFS), lamps.json, tags.json
    ├── scenes/               # main.tscn (màn chơi), player.tscn (nhân vật)
    └── scripts/
        ├── main.gd           # Nạp nhà kho, tạo va chạm, đèn, đặt nhân vật, khởi tạo máy quét
        ├── player.gd         # Điều khiển góc nhìn thứ nhất
        └── rfid/
            ├── tag_db.gd         # Thẻ RFID (EPC, SKU, khu vực) + phiên kiểm kê (toàn kho / theo mã)
            ├── rfid_reader.gd    # Mô phỏng sóng: tầm đọc, búp sóng, vật cản, RSSI, tốc độ đọc
            ├── scanner_device.gd # Máy cầm tay: mô hình, cò, LED, còi, định vị, chấm điểm
            └── scanner_screen.gd # Giao diện app trên màn hình máy
```

---

## 6. Sửa nhà kho hoặc máy quét

**Nhà kho:** sau khi sửa `warehouse6.blend`, xuất lại file cho game (chạy ở thư mục gốc repo):

```powershell
& 'C:\Program Files\Blender Foundation\Blender 5.3\blender.exe' -b warehouse6.blend --python tools\export_glb.py -- game\assets\warehouse6.glb
```

Script tự tạo lại các file sau:
- `lamps.json`: vị trí bóng đèn, lấy từ các vật liệu phát sáng (Emission).
- `tags.json`: vị trí từng kiện hàng để gắn thẻ RFID.

Danh sách object được gắn thẻ nằm trong biến `TAGGABLE` của script.

**Điểm xuất phát:** đặt một Empty tên `PlayerStart` trong Blender rồi xuất lại. Nếu không có `PlayerStart`, game dùng vị trí camera trong file Blender.

**Máy quét:** mô hình được dựng hoàn toàn bằng code trong `tools/build_scanner.py`. Sửa kích thước hoặc chi tiết trong script rồi chạy:

```powershell
& 'C:\Program Files\Blender Foundation\Blender 5.3\blender.exe' -b --factory-startup --python tools\build_scanner.py -- game\assets\scanner.glb preview.png
```

Tham số `preview.png` là tuỳ chọn: script sẽ render thêm ảnh xem trước từ 4 góc.

**Tinh chỉnh mô phỏng RFID:** các hằng số ở đầu `game/scripts/rfid/rfid_reader.gd`:
- `RANGE_AT_MAX`: tầm đọc ở công suất tối đa;
- `BEAM_HALF_ANGLE`: nửa góc búp sóng;
- `MAX_READ_RATE`: tốc độ đọc tối đa;
- mức suy hao theo từng loại vật cản trong hàm `_occlusion_db`.

Danh sách mã sản phẩm (tên, mã SKU) nằm trong `CATEGORIES` của `tag_db.gd`.

---

## 7. Đóng gói thành file .exe (tuỳ chọn)

1. Trong Godot: **Editor → Manage Export Templates → Download and Install**.
2. **Project → Export → Add… → Windows Desktop**.
3. Trong tab **Resources**, mục *Filters to export non-resource files*, điền `*.json`. Bước này bắt buộc, vì `lamps.json` và `tags.json` không phải tài nguyên Godot và sẽ bị bỏ sót nếu không khai báo.
4. Bấm **Export Project**, chọn nơi lưu file `.exe`. File `.pck` đi kèm phải nằm cùng thư mục với `.exe`.

---

## 8. Chạy kiểm tra tự động (cho nhà phát triển)

Game có sẵn vài chế độ chạy thử. Mỗi chế độ tự chạy một kịch bản, chụp màn hình rồi tự thoát (dùng bản `*_console.exe` của Godot để xem log):

```powershell
Godot_v4.7.2-stable_win64_console.exe --path game -- --screenshot=out.png
```
Chế độ này cho nhân vật đi thử, xoay chuột rồi chụp màn hình.

```powershell
Godot_v4.7.2-stable_win64_console.exe --path game -- --rfidtest=out
```
Chế độ này quét RFID, định vị, xác nhận và chụp các màn hình app. Thêm `--session=jerrycan` (hoặc mã loại khác trong `CATEGORIES`) để thử phiên theo mã sản phẩm.

```powershell
Godot_v4.7.2-stable_win64_console.exe --path game -- --devshot=out
```
Chế độ này chụp máy quét ở các tư thế.

---

## 9. Lưu ý

- **Git LFS:** gói miễn phí của GitHub có khoảng 1 GB dung lượng lưu trữ và băng thông LFS mỗi tháng. Mỗi lần sửa file `.blend` hoặc `.glb` sẽ tốn thêm dung lượng.
- **Nguồn thông số:** thông số máy quét lấy từ brochure *UHF RFID Reader RK26/RS35/RS36* (CipherLab, 08/2024) và [trang sản phẩm RS36 UHF RFID Reader](https://www.cipherlab.com/en/product-283665/UHF-RFID-Reader-RS36.html).
- **Không phải phần mềm chính thức:** giao diện app trong game là thiết kế mô phỏng chức năng, không phải app chính thức của hãng. Mô hình 3D tự dựng, không dùng logo. Tên CipherLab và RS36 là thương hiệu của chủ sở hữu.
