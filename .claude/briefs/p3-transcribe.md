# Brief: p3-transcribe — C 線《霧港》劇本機械轉錄

## 目標

把 `docs/story/c-line-script.md`（25 事件 + 3 結局，雙語，轉錄規格內嵌）機械轉錄成遊戲資料：`data/events.json`、`data/endings.json`、`translations/strings.csv`（en + zh_TW），接上事件插圖，重建可達性守護。**這是轉錄不是創作**——文字照抄劇本（zh 進 zh_TW 欄、en 進 en 欄），機制照機制標注；發現劇本自相矛盾或標注與 schema 對不上，停下回報，不得自行發明語意。

## 範圍

- `data/events.json`（P1 佔位 5 事件**全數替換**；起點 = ev_dock 放第一筆；ev_madness_onset 保留 id 文案全新——它是引擎強制轉場的固定入口）
- `data/endings.json`（ending_calm / ending_death / ending_madness，佔位文案依劇本「結局」節更新）
- `translations/strings.csv`（key 規則：`<id>.text`、`<id>.choice_<cid>`；結局文案 key 照既有慣例；改完 `godot --headless --path . --import` 重編，兩個 `.translation` 二進位一起 commit）
- `data/events.json` 的 `art` 欄接 `assets/art/events/` 的 25 張插圖（對照 manifest-events.json；若圖檔缺 `.import` sidecar，`--import` 會補，全部 commit）
- `tests/reachability_tests.gd`（按新內容重寫窮舉守護與閾值，見驗收 3）
- 其他既有測試**僅在**引用被替換的佔位事件 id/文案而紅掉時允許同步更新 fixture（如 event_state_tests 用 ev_alley 之類佔位 id 的），動之前 SendMessage 回報清單
- 其他檔案（`src/`、`scenes/`、harness）一律不碰

## 工作環境

- 工作目錄：`/Users/mike/Documents/self/my-game-wt-transcribe`（worktree）
- **第一步先跑 `godot --headless --path . --import`**（新 worktree 無 `.godot/` 快取，不跑會假性 Parse Error，約 1-2 分鐘）
- 分支：`wt/c-line-content/transcribe`；commit 全留在此分支；不 merge、不 push、不切分支、不動 worktree 之外的目錄
- Godot 4.7 CLI：`godot`

## Seam（測試邊界）

- 資料層：`EventDB.validate()`（= validate_data + validate_translations）對真實資料全綠是底線。**schema 判準以 `src/data/event_db.gd` 的載入/validate 規則為準**，不以任何文件縮寫為準——劇本標注（`item:X`→add_item、`flag:X`→set_flag、`requires item/flag/san_min/san_max`、`remove_item`、`ending:`、`hp:-999` 觸發強制 death 等）動筆前逐類對照 schema 確認支援；**任一類 schema 不支援（特別注意：remove_item、4 選項上限、requires 消耗語意）→ 停下回報，不得改 src/ 硬塞**。
- 行為層：`tests/reachability_tests.gd` 的窮舉 BFS 走 EventState 真實 seam（沿用既有手法）。
- 劇本內嵌的轉錄規則（檔頭 + 文末「轉錄注意事項」5 條 + 行內「轉錄注」）全部是規格，逐條照辦；ev_chandlery.a 的 goto 以行內轉錄注為準（ev_church）。

## 驗收標準（可執行）

1. `godot --headless --path . -s res://tests/run_tests.gd` → `ALL TESTS PASSED`（含 EventDB 對真實資料 validate 全綠、翻譯雙語完整）。
2. **對帳表**：回報附「25 事件 × (選項數/requires/effects/goto/art) 對照劇本」的逐事件核對表（機械生成即可），與「SAN 總帳」——每條主幹路徑的 SAN 收支對照劇本骨架（劇本注：graveyard +5 與 room7 +10 是僅有回復點，總帳必須吻合）。
3. **可達性守護重寫並實測定閾值**（劇本轉錄注意事項 4）：三結局從**預設開局**（HP70/SAN50，無局外加成）可達；`ending_calm` 最短路徑實測後把數值**寫死**進測試（預期 ≥6，若實測不符先回報再定案）；5 處洞見選項（san_max 閘）至少一處在窮舉內可見。閾值不得寫成「≥0」這類恆真。
4. **變異必紅，逐規則列全**（每發先印片段證明套上、cp 備份還原）：
   - 挑一條主幹 goto 改成不存在的 id → EventDB validate 必紅。
   - 挑一條 goto 改指向自己（斷頭迴圈使某結局不可達）→ reachability 必紅。
   - 刪 strings.csv 任一新事件的一列（en+zh_TW）→ validate_translations 必紅。
   - 把 ending_calm 最短路徑上任一 requires 拿掉（路徑變短）→ 最短路徑寫死閾值必紅。
   - 把任一事件 art 欄改成不存在的圖路徑 → 對應存在性守護必紅（用執行期同判準 ResourceLoader；若現無此守護，補進 reachability 或 event_db 測試側）。
5. **export_smoke 中立目錄**對最終內容 PASS（--export-pack 後 repo 外跑，哨兵自證）。
6. 完成後 commit（可多個，語義分段）。

## 紀律

- 測試紀律遵循 /tdd 精神：reachability 閾值先實測、再寫死、再變異證紅。
- 範圍外既有問題一律不處理，記入順路發現清單（已知不用報：M2/N6/N7/N8 在 backlog；ev_finale.grapple 樁隨佔位事件一併消失即可）。
- 數量僅供參考，以劇本實際內容與呼叫鏈為準（25 事件/3 結局/5 洞見/4 選項特例 3 個是我從劇本數的，以你逐行轉錄結果為準，不符先回報）。
- 規則互斥或無法同時滿足時，停下用 SendMessage 回報，不得自行取捨。

## 禁止事項

- 不碰 `src/`、`scenes/`、`tests/run_tests.gd` harness（唯一例外見「範圍」的 fixture 條款，先回報再動）
- 不改寫、不「潤飾」劇本文字——錯字也照抄並記進順路發現
- 不 merge、不 push、不切分支；不用 `git add .`、不用 `--force` 類參數

## 回報格式

done 時必附，缺一視同未完成：
1. commit hash（們）+ `git diff --stat 7a6c6c9..HEAD`
2. 測試 / 變異 / export_smoke **實際執行輸出**（含每發變異「已套上」的片段證據）+ 驗收 2 的對帳表與 SAN 總帳
3. 驗收標準逐條對照：達成 / 未達成 / 部分達成＋原因
4. 規則張力與偏離清單（無則明寫「無」）；發現當下即回報
5. 順路發現清單（無則明寫「無」）
6. **SendMessage 主動送完整報告給 main（帶 summary）**，idle 通知不算回報；未獲回應就重送並標明重送
