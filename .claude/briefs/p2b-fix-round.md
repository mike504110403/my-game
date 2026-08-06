# Brief: p2b-fix-round — P2b review 打回修正輪

## 目標

修復 code-reviewer 打回的 2 條 MAJOR（一條假防護、一條存檔失敗路徑全裸）與 4 條 MINOR。逐項如下（F1/F2 是 MAJOR，優先）：

- **F1（假防護）**：`tests/event_state_tests.gd:852` 寫 `String(value)`，summary 第一個值是 int，GDScript 的 `String()` 建構子不吃 int → 該測試函式在迴圈第一圈丟 `SCRIPT ERROR` 中止，「peek() summary never leaks the actual goto target id」這條 ★ 斷言一次都沒跑過，而全套照印 `ALL TESTS PASSED`。修法：`String(value)` → `str(value)`，並確認該 PASS 行真的出現在輸出裡。
- **F2（存檔失敗路徑）**：四個 `SaveStore.save()` 呼叫點忽略回傳值：
  - `scenes/ending.gd:90` — save 失敗仍在 :91 設 `_last_settled_instance_id`、:93 顯示「殘存記憶 +N」。玩家看到賺了點數，實際沒存到，且防重複旗標已設，這輪永遠結算不回來。
  - `scenes/meta.gd:163`（buy）、`:174`（equip）、`:185`（unequip）— 失敗時畫面照樣顯示已購買/已裝備，重開全部復原。
  必守不變式：(a) save 失敗 → **不設** `_last_settled_instance_id`（保留重試），玩家看到失敗訊息而非虛假的 +N；(b) 成功路徑下同一 run instance 仍恰結算一次（既有防重複測試不得變紅）；(c) meta 三操作失敗 → 記憶體狀態回到與磁碟一致（重載 `_store.load()` 即可）+ `_refresh()` + 畫面浮出失敗訊息，不得只留 push_error。
- **F3**：`tests/main_menu_open_apply_tests.gd:10-14` 檔頭註解與現況相反（寫「三重閘門 blocked pending decision、閘門仍只查 EventDB」——實際都做完了）。刪掉或改寫成現況。
- **F4**：`tests/meta_screen_tests.gd:107-114` 的自言自語 doc comment 整理成結論式描述；`:129` 斷言訊息錯誤（說 body_2 被擋是「0 points remain」，實際是 cost 12 > 8 點）——改成正確原因。
- **F5**：死 key `ui.meta.node_status_available`（`translations/strings.csv:32` + `src/data/event_db.gd:105` 的 `UI_TRANSLATION_KEYS`）全 repo 無人使用 → 兩處一起刪除。
- **F6**：`tests/meta_screen_tests.gd:93-95` 排版守衛斷在 BackButton（固定短文字，實質恆真）→ 改斷（或加斷）在 `_rebuild_tree_list()` 產生列的 info Label 葉節點上（那是 name — desc 字串串接、真正會撐爆的地方），斷言 `combined_minimum_size.x ≤ viewport 寬`。

## 範圍

- `tests/event_state_tests.gd`（F1）
- `scenes/ending.gd`、`scenes/meta.gd`（F2）
- `tests/main_menu_open_apply_tests.gd`（F3，僅註解）
- `tests/meta_screen_tests.gd`（F4、F6）
- `translations/strings.csv` + `src/data/event_db.gd` 的 `UI_TRANSLATION_KEYS`（F5，以及 F2 需要的新 key）
- `translations/*.translation`（CSV 改動後 `godot --headless --path . --import` 重編，兩個二進位一起 commit）
- F2 的失敗路徑測試放既有對應測試檔（`tests/ending_screen_tests.gd` / `tests/meta_screen_tests.gd`，以實際檔名為準）
- 其他檔案一律不碰

## 工作環境

- 工作目錄（worktree 絕對路徑）：`/Users/mike/Documents/self/my-game-wt-debt3`（已初始化過，`.godot/` 快取已在）
- 分支：`wt/meta-wiring/debt3`（沿用，base 現為 `0346843`）
- 所有指令在該路徑下執行；commit 全留在該分支；不 merge、不 push、不切分支、不動 worktree 之外的目錄
- Godot 4.7 CLI：`godot`

## Seam（測試邊界）

- F1：既有 `_test_peek_summary_never_reveals_transition_target` 修好後照原 seam（`EventState.peek()` 回傳的 summary dict）。
- F2：場景層 seam——`ending.gd` 的結算入口與 `meta.gd` 的三個按鈕 handler，配 SaveStore 的失敗注入（`meta_save_store_tests.gd:627` 的 `_test_save_aborts_on_write_error_without_renaming` 已示範怎麼讓 save 失敗，沿用同機制；若該機制無法從場景層注入，允許在 SaveStore 加最小測試注入 hook——這是唯一可越出範圍清單的情況，動之前 SendMessage 回報方案）。至少一條測試走真實組裝路徑（真場景 + 真 SaveStore 指到會失敗的路徑），注入點不得釘死成常數把待測的失敗分支遮掉。
- 玩家可見字串一律走翻譯 key（en + zh_TW 同步），不寫死字串（本專案 i18n 鐵則；F2 的失敗訊息**明確允許新增 key**，命名循 `ui.ending.*` / `ui.meta.*` 慣例，加進 `UI_TRANSLATION_KEYS`）。

## 驗收標準（可執行）

1. `cd /Users/mike/Documents/self/my-game-wt-debt3 && godot --headless --path . -s res://tests/run_tests.gd` → `ALL TESTS PASSED`，且輸出中 `grep "never leaks the actual goto target"` 至少 1 筆 PASS（F1 的斷言真的跑了）、`grep -c "Nonexistent 'String' constructor"` 為 0。
2. **雙向變異必紅**（每一發先印出變異後的實際程式碼片段證明變異套上了，再看紅綠；還原用 cp 備份法，禁 `git checkout --`）：
   - F1：在 `event_state.gd` 的 `peek()` summary 裡塞回 goto 目標（如 `summary["target"] = ...` 帶 `ev_alley`）→ 修好的 ★ 斷言必紅。
   - F2 逐呼叫點列全，四處各一條（不抽樣）：把 ending.gd 的 save 失敗處理拆掉（回到「失敗照設旗標照顯示 +N」）→ ending 失敗路徑測試必紅；meta.gd 的 buy / equip / unequip 三處各自拆掉失敗處理 → 各自的失敗路徑測試必紅。
   - F6：把 meta.gd 的 info Label 文字換成不截斷的超長字串（或把約束拿掉）→ 新排版斷言必紅（證明它不是恆真）。
3. F5 刪 key 後 `validate_translations()` 相關測試全綠（真實資料無殘留引用），`.translation` 二進位已重編並 commit。
4. F3/F4 為註解/訊息修正，肉眼查核：檔頭敘述與 HEAD 現況一致、斷言訊息與 fixture 數值一致。
5. 全部完成後 commit（可分 F1+F2 / F3-F6 兩個 commit，訊息註明對應 review 發現編號）。

## 紀律

- 測試紀律遵循 /tdd：F2 失敗路徑先寫紅測（現況裸奔 → 測試應紅）再修綠。
- 範圍外既有問題一律不處理：任務途中發現的既有 bug、壞味道、lint 錯誤、過期依賴…只要不在本 brief 範圍內，一律不修、不順手重構，記下來放進回報的「順路發現」清單即可。唯一例外：該問題直接擋住驗收標準達成——此時停下用 SendMessage 回報，等指示，不得自行擴大範圍。特別點名：reviewer 另有 M2（harness 偵測不到測試中途崩掉）與 N6（測試輸出 10 次 null-tree 噪音）**本輪明確不修**，已排入 backlog，不要順手動 `run_tests.gd` 的 harness 邏輯。
- 非同步失敗路徑一律要處理：F2 就是這條的落實；每條寫入操作（結算存檔、買、裝、卸）各配至少一條失敗路徑測試，失敗時 UI 必須有可見回饋，不得 fire-and-forget。
- 規則互斥或無法同時滿足時，停下用 SendMessage 回報，不得自行取捨。

## 禁止事項

- 不動 `tests/run_tests.gd` 的 harness 邏輯（M2 是獨立 backlog 任務）
- 不動 `src/meta/save_store.gd` 的寫入/驗證邏輯（唯一例外見 Seam 欄的注入 hook 條款，且須先回報）
- 不 merge、不 push、不切分支；不用 `git add .`、不用 `--force` 類參數
- 不順手重構範圍外程式碼

## 回報格式

done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat 0346843..HEAD`
2. 測試 / 變異的**實際執行輸出**（含每發變異「已套上」的程式碼片段證據；不是「已通過」三個字）
3. 驗收標準逐條對照：達成 / 未達成 / 部分達成＋原因
4. **規則張力與偏離清單**（無則明寫「無」）：發現張力當下就 SendMessage 回報，不准自行解掉再事後補記
5. **順路發現清單**（無則明寫「無」）
6. 完成時**必須用 SendMessage 主動送出完整報告給 main（訊息必帶 summary 欄位）**，idle 通知不算回報；送出後未獲回應就重送並標明重送
