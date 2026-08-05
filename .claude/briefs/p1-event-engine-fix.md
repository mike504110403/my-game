# Brief: P1 修正輪 — review 打回項（feature/event-engine 續作）

## 目標
補「佔位內容可達性」與「validate/拷貝語意的測試守護」+ 一批 MINOR 處方。在 `feature/event-engine`（HEAD 17f99c8）加 commit。

## 範圍
可動：`data/events.json`、`data/endings.json`、`src/events/event_state.gd`（僅刪 last_errors 與必要註解）、`src/data/event_db.gd`（T5 格式符驗證、T2 tone 欄位驗證）、`scenes/event.gd`、`scenes/ending.gd`、`scenes/main_menu.gd`、`tests/**`、`translations/strings.csv`（指定修正；改後 --import 並 commit .translation）。
不碰：其他一切。

## 修正項（reviewer 處方照做；互斥/與現實不符 → SendMessage 回報）

### MAJOR
1. **S1 佔位內容可達性**：改 events.json 讓**預設開局（無 config）**能真實走到三條路：`ev_alley` 補一個可重複進入、扣 san、不設 `searched` 的選項（如「聽牆內的低語」-8 san）；補一個可重入扣 hp 的選項（如「徒手撬門」-10 hp）。改完用窮舉驗證（reviewer 的手法：狀態記憶化 BFS 走 EventState seam）：events reached 含 `ev_madness_onset`、endings reached 含 `death`/`ending_madness`、`ev_ritual.insight` 在某狀態下 visible。窮舉腳本放 tests/（作為長期守護測試，斷言三個可達性——內容改壞就紅）。
2. **S2 validate/拷貝測試補齊**：validate 九類檢查各一條紅得起來的測試（required-ids、choices 非空、重複 event id、重複 choice id、event/choice/ending 三處 text_key、effects 白名單、ending 目標存在、goto/ending 至少一）；`items()`/`flags()` 回拷貝各一條（改回傳值斷言內部不變）。

### MINOR（規則契約補測 + 修正）
3. S3 交錯優先序補測 ×3（hp 先於 san、強制轉場勝過宣告 ending、forced madness 勝過宣告 goto/ending），並在 events.json 加一個同時扣 hp+san 的選項當回歸樁（放在新的扣資源迴圈裡即可）。
4. S4 刪 `last_errors()` + `_last_errors`（零呼叫端）。
5. T1 軟鎖出口：`main_menu._on_start_pressed()` 先跑 `EventDB.validate()`，非空 → push_error + 不進場；`event.gd._refresh()` 遇 `current_event().is_empty()` 且非結局 → push_error + 回主選單。
6. T2 endings.json 加 `tone`("good"/"bad") 欄位（EventDB 驗白名單），ending.gd 音效改讀 tone，刪子字串比對。
7. T4 鎖定原因分隔改格式 key `ui.event.locked_suffix`（en `%s — %s`／zh_TW `%s（%s）`）。
8. T5 `_validate_translations()` 加格式符數量比對（%d/%s 各 locale 要一致），配一條紅得起來的測試。
9. T6 選項 id 更名：`ev_ritual.flee`→`scrape`、`ev_start.flee`→`run_to_light`（翻譯 key 同步）。
10. T8 文案：`ui.main_menu.start` zh_TW 改「啟程」；`ui.event.locked_item` zh_TW 改「缺少必要道具」。
11. T3 `"hp": 999` 加註解說明是靠 clamp 全補（JSON 不能註解 → 在 event_db.gd schema 註解區或 events 檔頭旁的 README 註記，擇一）。
12. 硬化補測（reviewer 加碼清單）：add_item 去重、setup_run 失敗不污染狀態、choose 拒絕 hidden 選項、gating 優先序（san_min>item>flag>not_flag）——各一條，變異紅得起來。
13. T7 刪空目錄 tools/capture/（本機殘留）。

## 驗收標準（可執行）
1. 全套測試綠（附輸出）。2. `--quit-after 2` 無 error。
3. 變異紅→綠實跑 3 組（附輸出）：(i) 還原 S1 前的 events.json（拿掉新迴圈選項）→ 可達性窮舉測試紅；(ii) 拿掉 validate 的 required-ids 檢查 → 新測試紅；(iii) `items()` 改回傳本體 → 拷貝測試紅。其餘新測試表列（規則 → 測試名，逐一實測）。
4. 修正項逐條對照。

## 紀律
/tdd。變異驗證後乾淨還原。窮舉守護測試要控制成本（記憶化，秒級跑完）。

## 禁止事項
不動引擎核心規則語意（gating/結算順序/強制轉場的行為不變——只補測與內容）；不改 schema 其他部分；不 push；不動 dev/main；不碰 wip.md。

## 回報格式
done 必附：commit + diff --stat、3 組變異紅→綠輸出 + 新測試表列、可達性窮舉輸出（三條路可達的證據）、修正項逐條對照。
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）主動送出完整報告**——idle 通知不算回報；未獲回應就重送並標明重送。不要只結束回合。
