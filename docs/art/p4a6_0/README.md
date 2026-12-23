# P4-A6.0 普通步兵 3D 建模與 MultiMesh 動畫技術原型：審查報告

> **第二輪（P4-A6.0-R2）的報告在 [`r2/README.md`](r2/README.md)。** 本頁是第一輪（R1）的紀錄：
> 第一輪審查的結論是技術方向通過、美術未通過。本頁的圖是 R1 當時的畫面；
> `tools/art/capture_previews.sh` 現在產出的是 R2 的 01～15，R1 以對照的身分出現在其中。

狀態：`READY_FOR_ACCEPTANCE`（等待使用者與 Codex 的視覺審查，以及實機幀時間）。
本原型與正式遊戲隔離：正式遊戲仍是 v0.1.7 的方塊士兵，正式 APK 不含 `prototypes/` 的任何檔案。

概念圖與美術規範在 PR #12（`docs/art/reference/`），本目錄不重複收錄。

## 1. 怎麼重建

```bash
python3.13 -m venv .venv-art && . .venv-art/bin/activate
pip install -r tools/art/requirements.txt          # bpy 5.3.1、numpy、scipy、pillow
python tools/art/build_infantry.py                 # 重建三個 GLB 與 infantry_stats.json
tools/art/capture_previews.sh build/art_preview    # 01～13 圖與兩支影片（Godot 實際渲染）
godot --path . -s prototypes/infantry/perf_cli.gd -- --frames 240 --out perf.json
tools/art/export_prototype_apk.sh --release build/be-art-prototype.apk
```

只有重建模型與 01～03 三視圖需要 bpy。遊戲、`tools/check.sh`、正式 APK 建置都不需要 Blender。
GitHub Actions 的 `Art prototype` 工作流程會做同樣的事，產物見第 9 節。

## 2. 三種精度

同一支腳本、同一組比例與配色，差別只在分段數與細節開關。

| | Lite | Standard | High |
| --- | --- | --- | --- |
| 三角面（預算） | 402（300～500） | 990（700～1000） | 1604（1500～2000） |
| 頂點（Godot 匯入後） | 615 | 1504 | 2050 |
| GLB 大小 | 33.4 KB | 79.6 KB | 109.5 KB |
| surface／材質 | 1／1 | 1／1 | 1／1 |
| 300 人三角面 | 120,600 | 297,000 | 481,200 |
| 頂點＋索引記憶體（估算） | 約 25 KB | 約 60 KB | 約 83 KB |

共通：高 0.9 m、原點在腳底中心、面向 −Z、半寬 ≤ 0.205 m（隊形間距 0.42 m）、無貼圖、顏色全部是頂點色。
頂點數約是三角面的 1.3～1.5 倍，因為低模刻意保留硬邊（每個硬邊都要拆頂點）。
記憶體是用每頂點 36 bytes、每三角面 6 bytes 算的估計值，不是量測值。300 人的 instance buffer 是 24 KB（300 × 20 floats）。

細節差異：Lite 沒有眉毛、腰帶、背帶、肩章、背包扣與槍的配件；Standard 與 High 都有。High 另外有較厚的帽緣，各部位分段更多、更圓。

## 3. 圖片（04、06～13 是 Godot gl_compatibility 的實際畫面，1080×2316）

| 檔案 | 內容 | 來源 |
| --- | --- | --- |
| `01_infantry_front.png`、`02_infantry_side.png`、`03_infantry_back.png` | Standard 三視圖 | Blender Cycles，正交相機 |
| `04_infantry_game_camera.png` | 遊戲相機下的單兵 | Godot |
| `05_quality_comparison.png` | Lite／Standard／High 近看 | Godot |
| `06_before_after.png` | v0.1.7 方塊 vs 新模型（30 人） | Godot |
| `07_army_30.png`、`08_army_150.png`、`09_army_300.png` | 軍團 | Godot |
| `10_shadow_comparison.png` | 光照 A（無陰影）vs B（腳底接觸陰影） | Godot |
| `11_army_300_quality.png` | 300 人三種精度 | Godot |
| `12_extra_scale_comparison.png` | 模型縮放 1.0／0.85／0.7（額外） | Godot |
| `13_extra_army_300_detail_2x.png` | 300 人局部放大（額外） | Godot |

影片（離線算圖，逐格輸出後用 ffmpeg 合成 30 fps，**不代表任何裝置的即時幀率**）：
`video_single.mp4`（單兵：待機→跑步→射擊→跑步射擊→受擊閃光）、`video_army.mp4`（軍團：人數變化、左右移動、損失士兵）。
影片不進 repo，從 Actions artifact 下載。

## 4. 動畫與資料格式

沒有骨架、沒有 AnimationPlayer、沒有每個士兵一個節點。全部在 `infantry_proto.gdshader` 的 vertex 階段完成。

GLB 每個頂點帶的資料：

| 屬性 | 內容 |
| --- | --- |
| `COLOR_0` | 配色（線性值） |
| `TEXCOORD_0.x` | 部位 id：0 軀幹＋背包、1 左腿、2 右腿、3 手臂＋槍、4 頭＋頭盔 |
| `TEXCOORD_0.y` | 權重：關節處 0、末端 1（Blender 匯出會把 V 上下翻轉，shader 讀 1−v） |
| `TEXCOORD_1` | 該部位的關節位置（y, z） |

部位靠遮罩分，不靠高度猜，所以背包不會跟著腿擺。

每個士兵的 `INSTANCE_CUSTOM`：

| 欄位 | 內容 |
| --- | --- |
| r | 受擊閃光 0～1（與正式 `EntityRenderer` 相同） |
| g | 步伐相位（圈數，取小數） |
| b | 跑步量 0～1（待機 0、跑步 1，可平滑過渡） |
| a | 後座力 1→0（每次開槍設成 1 後衰減） |

相位、步頻、開槍時間差由士兵的穩定 id 乘無理數決定，不使用模擬層亂數，也不讀寫模擬狀態。
測試確認：移除士兵後，其餘士兵的位置與相位不變；300 人的相位不同步。

## 5. 與正式渲染器的三個差異（整合時要處理）

1. **Instance buffer 是 20 floats，不是 16。** 在 gl_compatibility 下，MultiMesh 沒開 `use_colors` 時 shader 的 `COLOR` 讀到的不是頂點色。
   原型開了 `use_colors` 並填白色，所以每個士兵多 4 個 float（300 人多 4.8 KB）。正式 `EntityRenderer` 是 16。
2. **頂點色要在 shader 裡還原一次。** compatibility 渲染器會把頂點色再做一次 sRGB→線性，結果過暗過飽和
   （頭盔量到 #001DCD）。shader 的 `undo_linearise` 修正後，無光照下量到的顏色與規範色差在 8-bit 的 2 以內
   （頭盔 #2062E8 對 #2463E8、背包 #D89A40 對 #D99A42）。
3. **匯入設定關掉了自動 LOD、切線與陰影網格。** 自動 LOD 會讓遠處士兵悄悄換成更低的面數，三種精度就比不出來了。

## 6. 效能（軟體算圖，只能比相對值）

環境：Xvfb + Mesa llvmpipe（CPU 軟體算圖），1080×2316，每個情境 240 幀取中位數。
**這不是手機數字，也不能換算成手機 FPS。** llvmpipe 的成本幾乎全在 CPU 上做頂點與像素運算，手機 GPU 的瓶頸分佈不同。

| 情境 | 幀時間中位（P95）ms | render CPU ms | render GPU ms | 填 buffer µs | draw calls | 三角面 |
| --- | --- | --- | --- | --- | --- | --- |
| 空場景 | 35.5（38.2） | 1.3 | 26.5 | 51 | 2 | 994 |
| v0.1.7 方塊 ×300 | 39.4（47.2） | 3.5 | 30.2 | 234 | 3 | 7,204 |
| Lite ×300 | 84.0（95.5） | 39.8 | 70.6 | 257 | 3 | 120,604 |
| Standard ×300 | 122.1（144.0） | 84.0 | 113.8 | 209 | 3 | 297,004 |
| Standard ×300（重複量一次） | 112.5（135.6） | 73.1 | 103.4 | 226 | 3 | 297,004 |
| High ×300 | 167.8（203.3） | 130.4 | 159.0 | 216 | 3 | 481,204 |
| Standard ×300，動畫關 | 117.2（142.8） | 79.9 | 110.2 | 227 | 3 | 297,004 |
| Standard ×300，接觸陰影 | 107.0（135.4） | 69.8 | 100.7 | 250 | 4 | 297,604 |
| Standard ×150 | 71.4（84.7） | 33.8 | 63.0 | 133 | 3 | 148,504 |
| Standard ×30 | 43.5（51.3） | 9.8 | 34.5 | 74 | 3 | 29,704 |

怎麼讀這張表：

- **draw call**：士兵模型本身 1 個。場景共 3 個（跑道、地面、士兵），開接觸陰影多 1 個。人數與精度都不影響 draw call。
- **量測雜訊約 10%**：同一個情境量兩次差 9.5 ms（122.1 對 112.5）。所以「動畫關省 4.8 ms」與「開陰影反而快 15 ms」
  都在雜訊範圍內，這次量測**分不出動畫與接觸陰影的成本**，只能說兩者都小於雜訊。要在手機上看。
- **三角面數是主要成本**：扣掉空場景後，Lite／Standard／High 約是 49／82／132 ms，大致隨面數增加。
- **填 instance buffer 約 0.2 ms**（GDScript 每幀寫 300 × 20 floats），與正式渲染器同一量級。
- **模擬層時間**：原型不跑模擬，不適用。
- **無法量測**：手機 GPU 時間、手機記憶體、發熱與耗電、實機 FPS。要用原型 APK 在手機上看畫面上的讀數。
- 另一次在機器較空閒時的量測整體快約 25%（Standard ×300 是 105 ms），相對關係相同。絕對值隨機器負載變動。

## 7. 與概念圖的差異、已知的美術問題

**像的地方**：Q 版比例（大頭盔、短腿）、藍盔白條、土黃背包、配色、耳罩、深色眼睛。

**不像或還不夠好的地方**：

1. **隊形內部只看得到頭盔。** 32° 俯角、間距 0.42 m、身高 0.9 m 時，前排擋住後排的身體，背包只在最後一排與邊緣看得到。
   這是相機與間距的幾何結果，不是模型問題。`12_extra_scale_comparison.png` 顯示縮到 0.85／0.7 倍後背包露出來，
   但士兵變小。所以在遊戲裡，**頭盔頂部的辨識度（白條、顏色）比身體細節重要**。
2. **槍朝正前方平舉**，概念圖是斜持在胸前。平舉是為了讓槍口位置與射擊方向一致，俯視時也看得到槍。
3. **比概念圖瘦**。寬度被間距 0.42 m 限制在 0.41 m，概念圖的肩寬與背包更誇張。
4. **正面臉部偏暗**。正式光照從後上方來，相機也在後方，遊戲中看不到臉，三視圖的正面則偏暗。
5. **平面著色的硬邊感**比概念圖的柔和渲染明顯，沒有描邊、沒有環境光遮蔽。
6. **Lite 近看明顯粗糙**（頭盔稜角、少了腰帶與背帶），但在 300 人的遊戲相機下與 Standard 幾乎分不出來（見 `11_army_300_quality.png`）。
7. 動畫是 shader 擺動，不是骨架動畫：腿是整段擺，沒有膝蓋彎曲；手臂與槍是同一個部位，只有後座力動作。

## 8. 建議

- **精度**：以 **Standard** 當候選，同時在手機上比 Lite。理由：300 人時兩者在遊戲相機下外觀差異很小，Lite 的面數只有四成。
  若手機上 Standard ×300 達不到 60 FPS，直接用 Lite。High 的額外細節在遊戲相機下看不出來，不建議。
  這是根據軟體算圖與截圖的判斷，**實機幀時間沒有量過，由使用者在手機上決定**。
- **接觸陰影**：畫面上讓士兵「站在地上」的效果明顯（`10_shadow_comparison.png`），多 1 個 draw call。成本要看手機。
- **整合（P4-A6.1，尚未開始）**需要決定的事：
  1. `EntityRenderer` 改成 20 floats 或另開一個士兵專用的渲染器。
  2. 動畫輸入（跑步量、開槍時間）從哪裡來：view 層從模擬狀態唯讀推導，不寫回模擬。
  3. 模型高度與間距的取捨（第 7 節第 1 點）。
  4. GLB 與 shader 從 `prototypes/` 搬到 `assets/`，並從匯出排除清單移出。

## 9. 下載

- 圖片：本目錄。
- 影片、GLB、原型 APK：GitHub Actions 的 `Art prototype` 工作流程，artifact 名稱
  `p4a6-0-infantry-previews`（圖、影片、perf.json）、`infantry-glb-models`、`be-art-prototype-<commit>-apk`。
- 原型 APK 的 package 是 `com.personal.battleevolution.artproto`，可與正式遊戲並存，不讀寫正式存檔，沒有申請任何權限。
