# Brief: meta-icons — 技能樹節點 + 碎片圖示（imgen 墨線風）

## 目標

用既有 `tools/imgen/` 管線（Gemini API，key 讀 ~/.config/gemini/api-key，**key 不進 repo 不進 log**）生成輪迴畫面用圖示，風格對齊專案美術方向（單色墨線版畫、深色羊皮紙底、墨黑 + 血紅強調——參考 assets/art/events/ 現有 25 張與 tools/imgen 內任何 style 校準資料）：

1. **12 顆技能節點圖示**（skill_tree.json 的 12 node id 命名）：body 系＝肉身/鐵意象、mind 系＝心神/燭焰意象、reinc 系＝輪迴/眼/漩渦意象；各系 1~4 階同母題漸強。方形構圖，建議 512x512。
2. **3 顆碎片圖示**：fragment_flesh／fragment_mind／fragment_vision，碎裂結晶質感、三系可辨識。
3. 輸出 `assets/art/skill_tree/<id>.png`，附 manifest（照 events 的 manifest 慣例，可重生）。
4. `godot --headless --path . --import` 讓 .import 檔生成，全部 commit。

## 範圍

assets/art/skill_tree/（新）、tools/imgen/ 下的 prompt/manifest 檔（若管線慣例如此）。不動其他任何檔。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-meta-icons（HEAD 62af0e5，開工先確認）
- 分支：wt/meta-synthesis/icons；git 一律 `git -C` 顯式路徑；不 merge、不 push、不切分支
- 開工先 `godot --headless --path . --import`；先讀 tools/imgen/ 的用法與現有 manifest 慣例再動

## Seam（測試邊界）

產圖任務，無程式邏輯。守門＝檔案存在 + import 成功 + 肉眼樣張。

## 驗收標準（可執行）

1. 15 張 png 全數存在、命名正確、各有 .import；`godot --headless --path . --import` 無錯誤。
2. 回報附每張的生成 prompt 摘要與 API 花費估計（累計預算 $1~2，超過先停下回報）。
3. 全套測試 ALL TESTS PASSED（不應有測試受影響；有就回報）。
4. commit。

## 紀律

- 風格拿不準先生 2 張樣張、對照 events 圖自查一致性再批量。
- API key 絕不出現在任何輸出、commit、log。
- 單張重試 ≤3 次，仍不合格就標記待重生、不無限燒 API。

## 禁止事項

- 不動 data/、src/、scenes/、tests/、translations/；不 push；不用 git add .、不用 --force 類參數

## 回報格式

done 必附：1. commit + diff --stat（基準 62af0e5）；2. 15 張清單 + 花費；3. 驗收逐條；4. 待重生清單（無則明寫「無」）；5. SendMessage 送 main（帶 summary），idle 不算回報。
