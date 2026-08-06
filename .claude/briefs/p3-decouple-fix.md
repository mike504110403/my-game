# Brief: p3-decouple-fix — 解耦 review 修正輪 + run_tests.gd 內嵌測試解耦

## 目標

修 reviewer 打回的 1 MAJOR + 3 MINOR，並追加一項新範圍：`tests/run_tests.gd` 內嵌的 9 條 EventDB fixture 測試同樣解耦（它們硬編 `get_event("ev_start")` 等真實 id，P3 內容合併後會紅，與五檔同族，大腦已裁定歸解耦側）。

- **F1（MAJOR，自我參照）**：`tests/event_state_tests.gd:248-249`、`:339-340` 拿 `_db().all_events()[0]` 算期望值——與實作 `event_state.gd:167` 同一條式子，「預設進入事件 = 載入順序第一個」規則在引擎測試檔內失去防護（reviewer 反序變異實證：紅的全在內容測試）。修法（兩全，reviewer 提供）：`_install_fixtures()` 把 `ev_fx_start` prepend 到 `db._event_order` 最前（仿 `main_menu_open_apply_tests.gd:84` 手法），斷言恢復寫死 `== "ev_fx_start"`。兩處測試同步改。
- **F2（負索引靜默）**：`tests/main_menu_open_apply_tests.gd:272` 的 `ritual_choices[insight_index]` 在 id 查找失敗時 `[-1]` 環繞到唯一 choice、保證靜默通過 → 索引前補 `check.call(insight_index != -1, ...)`。
- **F3（註解脫節）**：`tests/ending_settlement_tests.gd:78` 註解仍寫 ev_finale/accept，程式已是 `ev_fx_finale` → 更正。
- **F4（條件式注入死碼）**：`tests/scene_smoke_tests.gd:222-228`、`tests/main_menu_open_apply_tests.gd:93-99` 的 `if not db._events.has("ev_madness_onset")` 條件注入改成無條件覆寫，與 `event_state_tests.gd:196` 慣例對齊（消除真內容/最小內容行為分歧與死碼）。
- **F5（新範圍：內嵌測試解耦）**：`tests/run_tests.gd` 內的 9 條 EventDB fixture 測試（硬編 ev_start/ev_alley 等）改成注入合成 fixture，手法與五檔一致。**只准動那 9 條測試函式本體，harness 邏輯（測試登記/計數/輸出機制）一行不碰**。9 條的清單以你逐條盤點為準（數字僅供參考）；若某條實質是「真實資料 validate」類內容測試（本來就該掛真實內容），列出理由歸類為不改，回報中說明。

## 範圍

`tests/event_state_tests.gd`、`tests/main_menu_open_apply_tests.gd`、`tests/ending_settlement_tests.gd`、`tests/scene_smoke_tests.gd`、`tests/run_tests.gd`（僅內嵌測試函式本體）。其他一律不碰。

## 工作環境

- 工作目錄：`/Users/mike/Documents/self/my-game-wt-decouple`（沿用，base `faa6000`）
- 分支：`wt/c-line-content/test-decouple`；不 merge、不 push、不切分支
- Godot 4.7 CLI：`godot`

## Seam（測試邊界）

同原 brief：注入 seam（`db._events` / `db._event_order` prepend）、不新增生產碼注入點、fixture text_key 不進真實 CSV。

## 驗收標準（可執行）

1. 全套 `godot --headless --path . -s res://tests/run_tests.gd` → `ALL TESTS PASSED`（佔位內容基底）。
2. **F1 變異必紅**：`EventDB.all_events()` 反序回傳（reviewer 的那發）→ `_test_setup_defaults` / `_test_setup_reentry_fully_resets` 必紅（引擎測試檔自己守住，不再只靠內容測試）。附輸出。
3. **F5 解耦證明**：把 data/events.json 換成最小合法事件檔（cp 備份還原）→ run_tests.gd 內嵌測試中被你解耦的那批全綠；剩餘紅清單列出並逐條標注「內容測試，預期紅」。
4. **F2 變異必紅**：把 fixture 裡 insight choice 的 id 改掉（模擬查找失敗）→ 新增的 `insight_index != -1` 斷言必紅。
5. F3/F4 肉眼查核：註解與程式一致；兩處注入為無條件覆寫。
6. 完成後 commit（訊息註明對應 review 發現編號）。

## 紀律

- 每發變異先印片段證明套上；還原用 cp 備份法，禁 `git checkout --`。
- 範圍外既有問題不處理（`_db()` 四份重複、endings.json 耦合已入 backlog，不要順手動）。
- 規則互斥或無法同時滿足時，停下 SendMessage 回報。

## 禁止事項

- 不碰 `src/`、`scenes/`、`data/`、`translations/`、`tests/reachability_tests.gd`
- `run_tests.gd` 的 harness 邏輯（登記/計數/輸出/執行順序）不動
- 不 merge、不 push；不用 `git add .`、不用 `--force` 類參數

## 回報格式

done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat faa6000..HEAD`
2. 測試 / 變異 / 解耦證明**實際執行輸出**（含「已套上」片段證據）
3. 驗收標準逐條對照
4. 規則張力與偏離清單（無則明寫「無」）——上輪教訓：**「我判斷等價」的改寫也要列進偏離清單讓大腦覆核**，不能只寫在說明段
5. 順路發現清單（無則明寫「無」）
6. **SendMessage 主動送完整報告給 main（帶 summary）**，idle 不算回報；未獲回應就重送並標明重送
