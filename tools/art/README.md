# tools/art：普通步兵程序化建模（P4-A6.0）

開發期工具。遊戲本體、測試、`tools/check.sh` 與 APK 建置都不需要這裡的任何東西；
Blender（`bpy`）只在重建模型或算 Cycles 三視圖時才用到。

## 流程

```
infantry_materials.py   色票（sRGB）、動畫部位 id、關節位置
infantry_prims.py       基本幾何（放樣、圓管、凸包、倒角方塊）＋ 法線與頂點合併，純 numpy／scipy
infantry_parts.py       士兵各部位與三種精度（QUALITIES）
build_infantry.py       建立、檢查、匯出三個 GLB 與 infantry_stats.json
export_glb.py           bpy：建立 Blender mesh 並匯出 GLB
render_preview.py       bpy：Cycles 正／側／背三視圖
capture_previews.sh     Godot 實際渲染全部審查圖與兩支影片
compose_previews.py     把原始截圖排成並排比較圖
export_prototype_apk.sh 匯出獨立的原型 APK
plans/*.json            截圖與影片的鏡頭腳本
```

## 重建指令

```bash
python3.13 -m venv .venv-art && source .venv-art/bin/activate
pip install -r tools/art/requirements.txt          # bpy 5.3.1 需要 Python 3.13

python tools/art/build_infantry.py                 # → prototypes/infantry/models/*.glb、infantry_stats.json
python tools/art/build_infantry.py --no-export     # 只建立並檢查幾何，不需要 bpy
tools/art/capture_previews.sh                      # → build/art_preview/（需 Godot、Xvfb 或顯示器、ffmpeg）
tools/art/export_prototype_apk.sh --release        # → build/android/be-art-prototype-<sha>-release.apk
```

重建後跑 `tools/test.sh -gselect=test_infantry` 確認 Godot 匯入結果。
GLB 是提交進 repo 的產物；`build_infantry.py` 相同輸入會得到相同幾何（CI 的 Art prototype
工作會重建並比對 `infantry_stats.json`）。

## GLB 內的頂點資料

| 屬性 | 內容 |
| --- | --- |
| `COLOR_0` | 色票顏色，線性 RGB（glTF 規定）。 |
| `TEXCOORD_0` | x：動畫部位 id（0 軀幹與背包、1 左腿、2 右腿、3 雙臂與步槍、4 頭與頭盔）；y：沿部位的位置（0 在關節、1 在末端）。 |
| `TEXCOORD_1` | 該部位關節的 (y, z)，公尺。 |

座標：公尺、+Y 向上、-Z 為前、+X 為士兵右手邊，原點在兩腳之間的地面。
單一 mesh、單一 surface、單一材質；Godot 端以 `material_override` 套用
`prototypes/infantry/shaders/infantry_proto.gdshader`。

## 建置時的檢查（`build_infantry.py`）

退化三角面、重複面、繞向與法線一致、法線長度、腳底在 y = 0、總高 0.9 m、
半寬不超過隊形間距的一半（0.21 m）、五個動畫部位都有頂點、三角面數對照預算。
任何一項不符就不匯出並回傳非零。

## 素材來源

全部幾何由本目錄的腳本產生，沒有使用任何第三方模型、貼圖或掃描資料。
造型依據 `docs/art/reference/`（PR #12）的概念圖以人工判讀後寫成參數，沒有把圖片當成貼圖或模型輸入。
