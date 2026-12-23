# tools/art：普通步兵程序化建模（P4-A6.0，含第二輪 R2）

> 第三輪 R3 的高品質母模型是另一套腳本，在 `tools/art/r3/`，說明見 `tools/art/r3/README.md`。
> 本檔以下描述 R1 與 R2 的遊戲用低模流程，R3 沒有改動它們。

開發期工具。遊戲本體、測試、`tools/check.sh` 與 APK 建置都不需要這裡的任何東西；
Blender（`bpy`）只在重建模型或算 Cycles 三視圖時才用到。

## 流程

```
infantry_materials.py    色票（sRGB）、動畫部位 id、R1 關節位置
infantry_prims.py        基本幾何（放樣、圓管、凸包、倒角方塊）＋ 法線與頂點合併，純 numpy／scipy
infantry_parts.py        R1 士兵各部位與三種精度（QUALITIES）。第二輪起不再修改，保留作對照
infantry_r2.py           R2 士兵：尺寸常數、Lite／Standard、白條寬度參數
infantry_ao.py           R2 的頂點環境遮蔽（固定方向取樣，無亂數）
build_infantry.py        建立、檢查、匯出全部 GLB 與 infantry_stats.json（--only r1|r2 只建一組）
export_glb.py            bpy：建立 Blender mesh 並匯出 GLB（R1、R2 兩種頂點配置）
render_preview.py        bpy：R1 與 R2 的 Cycles 正／側／背三視圖
capture_plans.py         產生截圖與影片的鏡頭腳本（JSON），縮放與人數的組合都在這裡
capture_previews.sh      Godot 實際渲染全部審查圖與六支影片
compose_previews.py      把原始截圖排成 01～15 的比較圖
export_prototype_apk.sh  匯出獨立的原型 APK
check_apk_isolation.sh   檢查正式 APK 不含原型檔案
```

## 重建指令

```bash
python3.13 -m venv .venv-art && source .venv-art/bin/activate
pip install -r tools/art/requirements.txt          # bpy 5.3.1 需要 Python 3.13

python tools/art/build_infantry.py                 # → prototypes/infantry/models/*.glb、infantry_stats.json
python tools/art/build_infantry.py --no-export     # 只建立並檢查幾何，不需要 bpy
tools/art/capture_previews.sh                      # → build/art_preview/（需 Godot、Xvfb 或顯示器、ffmpeg）
tools/art/export_prototype_apk.sh --release        # → build/android/be-art-prototype-<sha>-release.apk
tools/art/check_apk_isolation.sh game.apk --prototype proto.apk   # 正式 APK 不含原型檔案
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

R2 的 GLB（`infantry_r2_*.glb`）多了三項資料，部位也多一個：

| 屬性 | 內容 |
| --- | --- |
| `TEXCOORD_0` | x：部位 id，同 R1，另加 5 背包；y：腿是髖到腳、手臂是肩（0）到手與槍（1）、軀幹是腰到肩。 |
| `TEXCOORD_1.x` | 頂點環境遮蔽 0.3～1（1 是完全開放）；光澤表面（頭盔）再加 2。 |
| `TEXCOORD_1.y` | 小腿權重：膝蓋以上 0、以下 1、膝蓋那一圈 0.5。 |

R2 的關節高度不放在頂點裡，由 `infantry_stats.json` 的 `r2` 區段提供給 shader 當 uniform。
R2 以瞄準姿勢建模（槍口朝正前方）；持槍姿勢由 shader 把手臂與槍繞 `carry_pivot` 轉過去。

座標：公尺、+Y 向上、-Z 為前、+X 為士兵右手邊，原點在兩腳之間的地面。
單一 mesh、單一 surface、單一材質；Godot 端以 `material_override` 套用
`prototypes/infantry/shaders/infantry_proto.gdshader`（R1）或 `infantry_r2*.gdshader`（R2）。

## 建置時的檢查（`build_infantry.py`）

退化三角面、重複面、繞向與法線一致、法線長度、腳底在 y = 0、總高（R1 0.9 m、R2 0.865 m）、
半寬上限（R1 0.21 m，即隊形間距的一半；R2 0.225 m，見下）、每個動畫部位都有頂點、三角面數對照預算。
任何一項不符就不匯出並回傳非零。

R2 的手臂加粗後全尺寸寬 0.43 m，比隊形間距 0.42 m 多 0.01 m；縮放 0.95 以下才完全在格子內。
第二輪比較的縮放是 1.00／0.90／0.85／0.80。

## R2 的參數在哪裡改

| 想改什麼 | 位置 |
| --- | --- |
| 身高、腿長、關節高度、肩寬 | `infantry_r2.py` 開頭的常數 |
| 軀幹粗細 | `TORSO_RINGS` |
| 白條寬度 | `STRIPE_HALF`、`STRIPE_NARROW` |
| 槍的位置與長度 | `GUN_GRIP`、`MUZZLE_LOCAL`、`add_gun` |
| 背包高度與大小 | `add_backpack` |
| AO 強度下限、臉部 AO 比例 | `build_infantry.py` 的 `AO_FLOOR`、`AO_SKIN_SHARE` |
| 跑步、後座力、持槍角度 | `prototypes/infantry/shaders/infantry_r2.gdshaderinc` 開頭的常數 |
| 光照 B／C 的強度 | 同上（`wrap`、`fill`、`sun`） |
| 比較圖的縮放、人數、鏡頭 | `capture_plans.py` |

## 素材來源

全部幾何由本目錄的腳本產生，沒有使用任何第三方模型、貼圖或掃描資料。
造型依據 `docs/art/reference/`（PR #12）的概念圖以人工判讀後寫成參數，沒有把圖片當成貼圖或模型輸入。
