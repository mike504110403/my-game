# Brief: Wave 1 修正第二輪 — Godot 骨架（feature/godot-scaffold）

## 目標
收掉複審挖出的 2 major + 4 個指定 minor。核心觀念：**驗證範圍必須涵蓋資源的所有消費者**——CSV 現在是 UI 字串唯一來源（上輪 S3 修法的後果），驗證卻只看卡牌/敵人 key。

## 範圍
`src/data/card_db.gd`、`tests/run_tests.gd`。其他不碰。

## 必修（major）

1. **UI 翻譯 key 納入驗證**：`card_db.gd` 加 `const UI_TRANSLATION_KEYS: Array[String]`（`ui.main_menu.title`/`.start`/`.quit`、`ui.battle.placeholder`/`.back` 五個），`_collect_translation_keys()` 一併收入。**變異必紅**：刪 CSV 的 `ui.main_menu.title` 列 → 測試紅。
2. **敵人 getter 防污染測試**：比照卡牌版補 `get_enemy()` / `all_enemies()` 兩條（含巢狀 intent_pattern 變更）。**變異必紅**：拿掉這兩個 getter 的 `.duplicate(true)` → 測試紅。

## 應修（指定 minor）

3. 卡牌 `effects` 空陣列改為錯誤（與 enemy `intent_pattern` 非空要求對稱）。**變異必紅**：清空任一卡（非 strike）的 effects → 測試紅。
4. `_validate_translations()` 的 `keys.is_empty()` early return 移到 CSV 讀取之後（消除「JSON 全掛時 CSV 損毀不報」的恆真點）。
5. `tests/run_tests.gd:8` 註解與現實對齊：補一條 `reload()` 測試（改用 duplicate 資料驗快取清除即可，不必碰磁碟），或刪掉註解裡的 reload 宣稱——擇一，建議補測試。
6. `_register_id()` 改名 `_reject_duplicate_id()`（名實相符）。

不處理（記錄在案即可）：reviewer minor #2（reload 內重複清容器）、#4（`!= key` 啟發式）、#6（雙迴圈同形狀）——判斷題，現階段不動。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出）。
2. 變異必紅三連（各附紅 + 還原綠輸出，不跑 `--import`）：(a) 刪 `ui.main_menu.title` 列；(b) 拿掉敵人 getter 的 duplicate；(c) 清空某卡 effects。
3. `git status` 乾淨（變異全還原）。

## 禁止事項
同前兩輪 brief；此輪不動 scenes/、data/、translations/。

## 回報格式
1. commit hash + `git diff --stat`（相對 dbfd84d）
2. 三組變異紅→綠實際輸出
3. 必修 2 + 應修 4 逐條對照
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合。
