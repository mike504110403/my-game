# Brief: p2b-fix-round2 — 複審 R1/R2 守衛補強（純測試，半輪）

## 目標

補 reviewer 複審實證的兩個守衛缺口，**不動任何產品碼**：

- **R1**：`meta.gd` 的 equip / unequip 存檔失敗後 `_save = _store.load()` 狀態還原**零測試覆蓋**（reviewer 變異實證：刪掉兩處還原全套照綠；buy 有覆蓋是因為斷言點在列外的 MemoryPointsLabel）。成因：`_save_failed_id` 機制把失敗那一列的按鈕文字無條件覆寫成 save_failed，遮住了狀態邏輯的輸出。**觀察點必須避開被覆寫的那一列**。
- **R2**：`tests/ending_settlement_tests.gd:196` 的 `check.call(not FileAccess.file_exists(missing_dir_path), ...)` 是恆真斷言（父目錄不存在、SaveStore 無 make_dir，該檔任何情況都不可能存在）→ 刪掉，或改寫成測得到的斷言（如「重試成功前工作路徑上無檔案」）。

## 範圍

- `tests/meta_screen_tests.gd`（R1）
- `tests/ending_settlement_tests.gd`（R2）
- **僅此兩檔**。`scenes/meta.gd`、`scenes/ending.gd` 等產品碼一律不碰——程式行為已被複審判定正確，本輪只補守衛。

## 工作環境

- 工作目錄：`/Users/mike/Documents/self/my-game-wt-debt3`（worktree，已初始化）
- 分支：`wt/meta-wiring/debt3`（沿用，base 現為 `7652367`）
- commit 留在此分支；不 merge、不 push、不切分支、不動 worktree 之外的目錄
- Godot 4.7 CLI：`godot`

## Seam（測試邊界）

場景層：真 `meta.tscn` 實例 + 真 SaveStore 指向會失敗的路徑（沿用本輪 F2 測試既有的故障注入手法）。R1 斷言設計採 reviewer 的觀察點方案（可微調，但觀察點必須在被覆寫列之外）：

- 存檔種成「持有 pallid_mask + grave_frost、1 個裝備槽、都未裝備」→ 注入存檔失敗 → equip pallid_mask →斷言 **grave_frost 那一列**的按鈕仍是可按的 "Equip"（還原被拿掉時 `_save.equipped` 留著幻影 pallid_mask → grave_frost 列變 no_free_slots 且 disabled → 紅）。
- unequip 比照設計反向情境（裝備中 → 注入失敗 → unequip → 用另一列或槽位敏感的觀察點斷言 `_save` 已還原成與磁碟一致）。

## 驗收標準（可執行）

1. `cd /Users/mike/Documents/self/my-game-wt-debt3 && godot --headless --path . -s res://tests/run_tests.gd` → `ALL TESTS PASSED`。
2. **變異必紅，逐處列全**（每發先印出變異後程式碼片段證明套上了；cp 備份還原，禁 `git checkout --`）：
   - 只刪 `_on_equip_pressed` 的 `_save = _store.load()` → R1 equip 新測試必紅。
   - 只刪 `_on_unequip_pressed` 的 `_save = _store.load()` → R1 unequip 新測試必紅。
   - （對照）既有 buy 覆蓋不受影響：只刪 buy 的還原 → 既有 buy 測試仍紅。
3. R2：恆真斷言已刪或改寫；若改寫，附「還原 F2 修正 → 該斷言紅」的變異輸出證明它測得到東西。
4. 完成後 commit（訊息註明 R1/R2）。

## 紀律

- 測試紀律遵循 /tdd：先在未變異的程式上寫測試確認綠，再用變異證明紅得起來。
- 範圍外既有問題一律不處理，記入順路發現清單。M2/N6 backlog 照舊不碰，不動 `run_tests.gd` harness。
- 規則互斥或無法同時滿足時，停下用 SendMessage 回報，不得自行取捨。

## 禁止事項

- 不碰任何 `scenes/` 與 `src/` 檔案（本輪純測試）
- 不 merge、不 push、不切分支；不用 `git add .`、不用 `--force` 類參數

## 回報格式

done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat 7652367..HEAD`
2. 測試 / 變異**實際執行輸出**（含每發變異「已套上」的片段證據）
3. 驗收標準逐條對照
4. 規則張力與偏離清單（無則明寫「無」）
5. 順路發現清單（無則明寫「無」）
6. **SendMessage 主動送完整報告給 main（帶 summary）**，idle 通知不算回報；未獲回應就重送並標明重送
