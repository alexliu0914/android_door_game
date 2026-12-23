# tools/art/r3：普通步兵 R3 高品質母模型（P4-A6.0-R3）

R3 是「先把造型做對」的母模型：用 Blender Python API（`bpy`）程序化建立，只供美術審查。
它**不是遊戲資產**：正式遊戲、原型 APK、`tools/check.sh`、日常 CI 都不讀這裡的任何輸出。
R1、R2 的腳本與 GLB 原封不動（`tools/art/infantry_*.py`、`prototypes/infantry/models/`）。

造型依據：`docs/art/reference/r3/infantry-turnaround.jpg`（Reference B，決定比例）與
`docs/art/reference/r3/infantry-concept.jpg`（Reference A，決定材質氛圍與持槍輪廓）。

## 檔案

```
spec.py        比例（公尺）與色票。每個數值後面註明它在三視圖上量到的像素，可重新量測
geo.py         基本幾何：放樣（loft）、沿路徑掃掠（tube）、旋轉體（lathe）、分段方塊、縫線
rig.py         姿勢：沒有骨架，用兩段式 IK 算關節，四肢每個姿勢重新生成（不會有蒙皮塌陷）
poses.py       A-pose、持槍、射擊（含後座）、跑步循環
body.py        軀幹、衣領、門襟、手臂、手套、褲管、褲口、口袋、靴子、鞋底
head.py        頭、頭髮、頭盔殼、帽緣、白條、耳罩
gear.py        披肩、背包、皮帶、胸前背帶、扣環
weapon.py      玩具衝鋒槍（獨立一組物件、自己的座標系，可整組替換）
mats.py        材質（每種表面一個 Principled BSDF）
face_tex.py    臉部貼圖產生器（Pillow 向量繪製，2048×2048）
figure.py      依姿勢組裝全部物件、統計面數
studio.py      Cycles 攝影棚：三盞面光、陰影承接面、相機
../build_r3.py     建模＋檢查＋輸出 .blend／.glb／臉部貼圖／r3_stats.json
../render_r3.py    全部靜態圖、遊戲相機圖、影片影格
../compose_r3.py   把算圖與參考圖排成比較圖
../render_r3.sh    一個指令做完以上全部並壓成 MP4
```

## 重建

```bash
python3.13 -m venv .venv-art && source .venv-art/bin/activate
pip install -r tools/art/requirements.txt        # bpy 5.3.1（需要 Python 3.13）、numpy、scipy、pillow

python tools/art/build_r3.py                     # → build/art_r3/model/（約 20 秒）
tools/art/render_r3.sh                           # 全部圖與影片 → build/art_r3/（4 核 CPU 約 130 分鐘，影片佔 70 分鐘）
tools/art/render_r3.sh --quick --no-video        # 只要靜態圖、低取樣（約 15 分鐘）
python tools/art/render_r3.py --only 05_R3_front,09_R3_face_closeup   # 只重算指定的圖
python -m r3.face_tex face.png                   # 在 tools/art/ 底下執行，只重畫臉部貼圖
```

輸出都在 `build/art_r3/`（已被 `.gitignore` 排除，資料夾內有 `.gdignore`，Godot 不會匯入）。
GitHub Actions 的 `Art prototype` 工作流程有 `r3-master` 這個 job，會把整個資料夾存成
artifact `p4a6-0-r3-infantry-master`。

## 建模方式

- **全部是四邊形控制網格＋ Subdivision Surface（2 級）**，沒有手動雕刻。圓潤度來自細分曲面，
  不是堆面數；`.blend` 裡修改器都還在，可以直接在 Blender 調整控制網格。
- 軀幹、四肢、靴子、手套是沿路徑的超橢圓截面放樣；頭盔殼是依經度變化下緣高度的球面網格，
  加 Solidify 得到厚度，帽緣是沿下緣掃掠的圓管。
- 白條是貼著頭盔曲面算出來的獨立帶狀曲面（有厚度），不是貼圖也不是長方形。
- 耳罩、扣子、鉚釘、槍管是旋轉體；背包、口袋、槍身是分段方塊＋ Bevel ＋細分。
- 披肩是「頸圈 → 邊緣」的參數曲面，邊緣的外伸量與高度依角度查表（`spec.CAPE_EDGE`）。
- 縫線是沿曲線排列的小菱形幾何（頭盔白條兩側、披肩邊緣、背包上蓋、背帶、門襟、口袋）。
- 臉：眼睛、眉毛、嘴、腮紅是貼圖（正面投影 UV），鼻子是幾何。

## 姿勢

沒有 Armature。`rig.solve(pose)` 算出軀幹、頭、手、腳、武器的剛體座標系與肘、膝的位置；
剛體零件用矩陣擺放，袖子與褲管沿「肩→肘→腕」「髖→膝→踝」重新放樣。
同一個零件在所有姿勢的控制網格頂點數相同（`build_r3.py` 會檢查），
之後若要烘成 Vertex Animation Texture 或 shape key，拓撲是對得上的。

`build_r3.py` 的檢查：A-pose 腳底在地面（±4 mm）、身高 0.86 m（±12 mm）、四肢末端離目標不超過 2 cm、
各姿勢控制網格一致、跑步循環 8 個取樣點都沒有踩進地面。

## 材質與貼圖

每種表面一個 Principled BSDF（共 23 個材質槽，見 `mats.SURFACES`）：
頭盔烤漆（clearcoat）、制服布料（sheen ＋細雜訊凹凸）、皮革三種深淺、金屬扣環（metallic 1）、
手套、皮膚（次表面散射）、披肩、橡膠鞋底、武器四色、兩種縫線。

- Base Color、Roughness、Metallic 是常數，GLB 會帶著。
- 布料與皮革的細紋是程序化 bump，**只有 Cycles 看得到，GLB 不帶**。
- 唯一的貼圖是臉部 base color（`r3_face_basecolor.png`，2048×2048，由 `face_tex.py` 產生）。
- 沒有烘焙 Normal／AO 貼圖，也沒有整體 UV 展開（只有頭部有 UV）。這是下一階段減面時要做的事。

## 已知限制

- GLB 是「套用修改器後的靜態姿勢」，沒有骨架與動畫；每個姿勢一個檔。
- 約 29 萬三角面、66 個物件、23 個材質：不能直接放進遊戲。
- 手是連指手套，沒有分開的手指；握槍是手套包住握把的近似。
- 披肩是剛性的，手臂抬起時靠 `cape_lift` 把前片抬高避免穿插，沒有布料模擬。
