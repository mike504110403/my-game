# Brief: Wave 1 修正 — Godot 骨架退件重做（feature/godot-scaffold）

## 目標
修復 code review 指出的問題。兩個核心觀念：(1) **CSV 是翻譯的真理來源**——`validate()` 必須直接讀 `res://translations/strings.csv` 做 key 完整性檢查，並交叉比對編譯後的 `.translation`（不一致 = `.translation` 過期 = 錯誤），讓文件指定的測試指令不需額外步驟就能抓到 CSV 改動；(2) **載入失敗必須可觀測**——任何被丟棄的壞資料都要進錯誤清單。

## 範圍
同原 brief：`src/**`、`scenes/**`、`data/**`、`translations/**`、`tests/**`。`project.godot` 僅必要時動。其他不碰。

## 必修（major）

1. **S1 翻譯驗證改雙來源**：`_validate_translations` 用 `FileAccess` 直接讀 CSV 驗 key 覆蓋（en + zh_TW），再比對 `tr()` 編譯結果與 CSV 一致性；CSV 缺 key 或 `.translation` 過期都要進 errors。修完後「刪 CSV 一列 → 測試紅」必須在**不跑 `--import`** 的情況下成立。
2. **S2+ST8 數值正規化**：`_load()` 把 `cost`/`san_cost`/`effect.value`/`max_hp`/intent `value` 轉 int；validate 收緊為「整數值」（`v is int or (v is float and floor(v)==v)`），JSON 寫 `1.5` 要被抓。順帶抽 `_is_int_value()` 共用、重複 id 檢查收成一個 helper。
3. **ST1 防污染**：`get_card`/`get_enemy`/`all_cards`/`all_enemies` 回傳 `.duplicate(true)`，呼叫端改拿到的 dict 不得影響下次取值（加一條測試證明）。
4. **ST2 載入錯誤可觀測**：`_load()` 收集 `_load_errors`（非 Dictionary 項、缺/空 id 等，含索引位置），`validate()` 開頭併入。**變異必紅**：刪一張卡的 `id` → 測試紅。
5. **ST3 card effect 的 `target` 必填**：缺 key 即報 `missing target`（不是有 key 才驗值），並修掉誤導註解。**變異必紅**：刪任一卡 effect 的 `target` → 測試紅。

## 應修（minor）

6. S3：`.tscn` 裡玩家可見 `text` 改填翻譯 key 或留空由腳本設定，消除與 CSV 的漂移（`battle.tscn` 的 "Battle Scene" vs CSV 的 "Battle Scene (Wave 2)"）。
7. ST4：JSON 解析改 `JSON` 實例 `parse()`，四種失敗（檔案不存在/open 失敗/語法錯/root 非 Array）各給明確錯誤訊息（語法錯含行號）。
8. ST5：加 `reload()`（清 `_loaded` 與快取重載）。
9. ST6：測試中寫死 strike 數值的斷言改為形狀斷言（has key + 型別），數值正確性留給 validate。
10. ST7：測試入口對 `CardDB` autoload 取得失敗做 null 檢查，輸出 `TESTS FAILED` 而非引擎堆疊。

## Seam
不變，但正式承認 `all_enemies()` 為第五個公開方法（review 記錄在案）。測試指令維持 `godot --headless --path . -s res://tests/run_tests.gd`（不得要求額外前置步驟才能抓到 CSV 變異）。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出）。
2. `godot --headless --path . --quit-after 2` 無 script error。
3. 變異必紅四連（各附紅輸出 + 還原綠輸出，全部**不跑 `--import`**）：
   (a) 刪 CSV 的 `card.strike.name` 列 → 紅，訊息指出 key 缺失；
   (b) 刪一張卡的 `id` → 紅，訊息含索引位置；
   (c) 刪一張卡（非 strike）effect 的 `target` → 紅；
   (d) 把某卡 `cost` 改 `1.5` → 紅。
4. 防污染測試：改 `get_card()` 回傳值後重取，值未變。

## 禁止事項
同原 brief；另：不改 schema 欄位名、不動 `docs/`、`CLAUDE.md`（測試約定的文件更新由大腦處理）、不 push。

## 回報格式
1. commit hash + `git diff --stat`（相對 7cbbed1）
2. 四組變異紅→綠實際輸出 + 防污染測試輸出
3. 必修 5 + 應修 5 逐條對照
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合——只結束回合我收不到內容。
