# Brief: card-ui-fix — card-ui review 修正輪（道具名 i18n + 假防護補洞 + 顯示修正）

## 目標

code-reviewer 對 wt/event-card-ui/card-ui 的發現，修 1 MAJOR + 5 MINOR：

- **F1（ST1 MAJOR + ST3）道具名走翻譯表**：建立 `item.<id>.name` key 慣例。五個 run 道具（brass_key、diary、ferry_ticket、salt_charm、whiskey）各加 en/zh 兩欄一列到 strings.csv（放 ui.* 區塊之後、ev_* 之前，自成一段）。道具中文/英文名從 docs/story/c-line-script.md 的敘述取（例：brass_key→黃銅鑰匙/Brass Key），拿不準的在回報列出待裁定。`scenes/event.gd` 的 feedback（:251,255）與 peek summary（:202,206）兩處都改吃 `tr("item.%s.name" % id)`。同時把六個 ui.event.feedback.* key 與五個 item.*.name key 全部登記進 `src/data/event_db.gd` 的 UI_TRANSLATION_KEYS（本輪例外授權動 src/ 的唯一範圍）。
- **F2（ST2）恆真斷言修正**：`tests/event_feedback_tests.gd:90` 的 `text.find("HP") == -1` 在 zh 環境恆真。改為 locale 無關的斷言：`text.split(" · ").size() == 1`（san-only 只有一段），同時補上「不含道具片段」的驗證。
- **F3（ST4）已持有道具不顯示「收入行囊」**：EventState 在道具已持有時仍寫 applied["added_item"]。在 `scenes/event.gd` 內修（不動 src/events/）：choose() 前 snapshot `_state.items()`，added_item 已在 snapshot 裡就不產生該段。加測試：EventState 真實 seam 驅動，先讓玩家持有 brass_key 再選 add_item:brass_key 的選項，feedback 不得含道具段。
- **F4（ST5）**：`scenes/event.gd:28-29` 恢復 class doc block 與 `const EventState` 之間的空行（全 repo 慣例）。
- **F5（ST8）**：FeedbackLabel 的文字用 `[center]` bbcode 包裹置中，與卡面其他元素同軸。
- **F6（ST9）**：測試 fixture 的 'noop' 選項（index 1）從沒被用到。補一個測試：先選有 delta 的選項（label 可見）、再選 noop → label 回到不可見（class doc :25-26 宣稱的清除行為）。

## 範圍

scenes/event.gd、tests/event_feedback_tests.gd、translations/strings.csv（僅新增 item.*.name 五列）、translations/*.translation（--import 重生）、src/data/event_db.gd（僅 UI_TRANSLATION_KEYS 陣列）。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-card-ui（沿用，HEAD 應為 f3d5bc5）
- 分支：wt/event-card-ui/card-ui，commit 全留在此分支
- 不 merge、不 push、不切分支；快取已建，不用重跑 --import 起手（改 CSV 後才要）
- Godot 4.7 CLI：godot

## Seam（測試邊界）

同前輪：組裝邏輯走純函式測試、道具抑制走 EventState 真實 seam、UI 層沿用既有驅動方式。

## 驗收標準（可執行）

1. 全套測試 ALL TESTS PASSED。
2. **變異必紅**（cp 備份、先證套上、逐發回報）：
   - a. F3 的 snapshot 抑制邏輯拿掉（恢復無條件顯示）→ F3 新測試必紅。
   - b. F1 改回直接嵌 raw id（去掉 tr()）→ TranslationCheck 或 F1 相關斷言至少一處必紅；若現有防護抓不到，補一個能抓到的斷言再證紅。
3. 肉眼查核：F4 空行、F5 [center]、F2 斷言確為 locale 無關。
4. grep 佐證：scenes/ 內不再有任何直接顯示 raw item id 給玩家的路徑（feedback + peek 都走 item.*.name）。
5. commit（訊息註明對應 F 編號）。

## 紀律

- 變異先證套上再看紅綠；cp 備份還原；FAIL 走 stderr 要 2>&1。
- src/ 只准動 event_db.gd 的 UI_TRANSLATION_KEYS 陣列，多一行都不行。
- 道具名翻譯拿不準就先用最直白的譯法並在回報標記待裁定，不要卡住。

## 禁止事項

- 不動 src/events/、data/*.json、ev_* 與 ui.* 既有 CSV 列、scenes/event.tscn 之外的場景檔（event.tscn 若 F5 需要也可動）
- 不 push；不用 git add .、不用 --force 類參數

## 回報格式

done 時必附：1. commit hash + diff --stat（基準 f3d5bc5）；2. 測試/變異實際輸出；3. 驗收逐條對照；4. 道具名翻譯對照表（含待裁定標記）；5. 張力/偏離與順路發現（無則明寫「無」）；6. SendMessage 送 main（帶 summary），idle 不算回報。
