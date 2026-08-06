# Brief: p3-content-fix — P3 內容 review 修正輪（D1 強制發狂守護 + 文件對齊）

## 目標

修內容 review 打回的 2 MAJOR + 4 MINOR。核心是 D1：reachability 重寫時丟掉了舊版的 `ev_madness_onset` 可達性斷言，兩條新 walkthrough 又都刻意避開強制轉場——「SAN 歸零→強制轉入發狂線」這個 CLAUDE.md 招牌機制與發狂線三事件（入度全為 0，只有強制轉場一條入邊）在真實內容上零測試覆蓋。

- **F1（D1，MAJOR）**：`tests/reachability_tests.gd` 照現成 `_run_walkthrough()` 慣例加第三條 walkthrough——強制發狂路線。reviewer 已用獨立鏡像驗證的 16 步路線（SAN 軌跡在括號內，直接可用，自行複核）：
  `dock.follow_paste → streets.stop_passerby → followed.turn_and_face → inn.press_pause → room7.read_all → streets.stop_passerby → followed.turn_and_face → inn.go_upstairs → room7.read_all → streets.stop_passerby → followed.turn_and_face → inn.go_upstairs → room7.read_all`（50→47→45→38→35→27→25→18→18→10→8→1→1→**0**，第 13 步強制轉入）`→ madness_onset.walk_back_eyes_open → mad_streets.go_read_notices → mad_notices.take_bucket`（ending_madness）。
  斷言三件事：(a) 第 13 步的 `applied.transition == "forced_madness"`；(b) 該步後 `current_event().id == "ev_madness_onset"`；(c) 走完 `outcome() == "ending_madness"`。`_run_walkthrough()` 目前只斷最後一步 transition——擴充它支援「指定某中途步的預期 transition」或拆兩段跑，擇一，不得為此改 src/。
- **F2（S1+S2，MAJOR+MINOR）**：`data/README.md` 的 events.json 章節整段還在描述已刪除的 `ev_finale.grapple` 樁——刪掉過期段，改寫為 P3 現況，並補一條 `ev_mad_priest.take_empty_place` 註記（hp:-999 + schema 補位 `ending_death` 的等價推理：`_resolve_transition()` 先判 hp≤0，max_hp 吃滿加成也才 110，-999 必 clamp 到 0，宣告結局永遠輪不到、與強制結果同值）。
- **F3（D2）**：`_state_key()` 把舊版五行 doc comment 搬回來（`git show 38f4c95^:tests/reachability_tests.gd` 可取），說明 `encounter_count` 刻意排除的理由。
- **F4（D3）**：`_clone()` 補抄 `_insight_always` 與 `_foresight_charges` 兩欄（消除「帶 config 起步的 BFS 會靜默跑錯圖」的坑），或補註解說明為何可略——優先補抄。
- **F5（D4）**：內容規模常數 25 釘三處——`reachability_tests.gd:222` 那條與 run_tests.gd 重複，刪除或抽具名常數，擇一並在回報說明；`:231` 的 `checked == 25` 作為 art 檢查錨點保留。
- **F6（D5）**：確認 `reachability_tests.gd:46-49`、`:82-83` 引用的 `.claude/briefs/p3-transcribe.md` 現已存在於 repo（大腦已補 commit 在你分支的上游 feature，會在你 pull 裁定訊息後合入——見工作環境）；引用文字若與實際路徑不符再修正措辭。

## 範圍

`tests/reachability_tests.gd`、`data/README.md`。其他一律不碰（events.json/CSV 內容零改動——D1 是測試缺口不是內容缺陷）。

## 工作環境

- 工作目錄：`/Users/mike/Documents/self/my-game-wt-transcribe`（沿用）
- 分支：`wt/c-line-content/transcribe`。**動工前先 `git merge feature/c-line-content`**（大腦已在 feature 補 commit 三份 P3 brief + 劇本注 4 洞見數對齊；此 merge 為本任務例外授權，僅此一次、僅此方向）
- 不 push、不切分支；Godot 4.7 CLI：`godot`

## Seam（測試邊界）

與既有 reachability_tests.gd 相同：EventState 真實 seam 上的腳本化 walkthrough；README 為文件。

## 驗收標準（可執行）

1. 全套 `godot --headless --path . -s res://tests/run_tests.gd` → `ALL TESTS PASSED`，新 walkthrough 的三條斷言 PASS 可見。
2. **F1 變異必紅**（每發印片段證明套上、cp 備份還原）：
   - a. 把路線上 `ev_followed.turn_and_face` 的 `san:-7` 改 `-1`（SAN 抽不乾）→ 強制發狂 walkthrough 必紅。
   - b. 把 `event_state.gd` 的強制發狂轉場臨時改成宣告結局優先（或直接跳過 forced_madness 分支）→ 斷言 (a) `forced_madness` 必紅（證明斷言真的在驗 transition 種類，不只是位置）。此發動 src/ 僅限變異期間，做完立即還原並附 diff 為空證據。
3. F2 肉眼查核：README 無 ev_finale 殘留（grep 零命中）、take_empty_place 註記在。
4. F3/F4/F5/F6 肉眼查核逐項對照。
5. commit（訊息註明對應 review 發現編號）。

## 紀律

- 變異先證套上再看紅綠；還原用 cp 備份法。
- 範圍外不處理（D3 若你發現其他欄位也該抄，先回報再動）。
- 規則互斥或無法同時滿足時，停下 SendMessage 回報。

## 禁止事項

- 不動 `data/events.json`、`translations/`、`src/`（變異 2b 的臨時改動除外，須還原）、五個引擎測試檔、`run_tests.gd`
- 不 push；不用 `git add .`、不用 `--force` 類參數

## 回報格式

done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat`（基準：你動工前的 HEAD）
2. 測試 / 變異**實際執行輸出**（含「已套上」片段與 2b 的還原 diff 為空證據）
3. 驗收標準逐條對照
4. 規則張力與偏離清單（無則明寫「無」；自判等價的改寫也要列）
5. 順路發現清單（無則明寫「無」）
6. **SendMessage 主動送完整報告給 main（帶 summary）**，idle 不算回報；未獲回應就重送並標明重送
