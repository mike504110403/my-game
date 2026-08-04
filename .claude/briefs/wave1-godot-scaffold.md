# Brief: Wave 1 — Godot 專案骨架（feature/godot-scaffold）

## 目標
建立 Sanity Toll 的 Godot 4.7 專案骨架：資料驅動卡牌/敵人 schema、i18n 翻譯表、headless 測試框架，讓 Wave 2 戰鬥 loop 有地基。

## 範圍
可動：`project.godot`、`icon.svg`、`src/**`、`scenes/**`、`data/**`、`translations/**`、`tests/**`。
`docs/`、`tools/`、`.claude/`、`CLAUDE.md` 不碰。

## Seam（測試邊界）
1. `CardDB` autoload（`src/data/card_db.gd`）公開 API：`get_card(id) -> Dictionary`、`get_enemy(id) -> Dictionary`、`all_cards() -> Array`、`validate() -> Array`（錯誤字串清單，空陣列 = 資料合法）。
2. CLI：`godot --headless --path . -s res://tests/run_tests.gd` → stdout 末行 `ALL TESTS PASSED`、exit 0。

測試只打這兩個 seam。至少一條測試走真實組裝路徑：從實際 `res://data/cards.json` + `res://translations/strings.csv` 載入驗證——**參照物必須獨立於被測物**，不得在測試裡 hardcode 一份卡牌資料當標準答案。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附實際輸出）。
2. `godot --headless --path . --quit-after 2` 啟動主場景無 script error。
3. `data/cards.json` ≥12 張佔位卡：attack/skill/power 各 ≥3、褻瀆卡（`san_cost>0`）≥2、madness 卡 ≥2。
4. `data/enemies.json` ≥3 隻，各含 `intent_pattern`。
5. `translations/strings.csv` 有 en + zh_TW 欄，所有卡/敵人的 `name_key`/`desc_key` 皆有兩語翻譯；測試驗證無缺 key。
6. **變異必紅證明**：暫時刪掉一張卡在 strings.csv 的 key → 測試必須紅（附輸出）→ 還原 → 綠（附輸出）。

### Schema 規格（Wave 2 依賴，欄位名不可改）
- card: `id`, `name_key`, `desc_key`, `cost`(int), `type`("attack"|"skill"|"power"|"madness"), `rarity`("common"|"uncommon"|"rare"|"special"), `san_cost`(int, 預設 0, >0 = 褻瀆), `effects`: [{`op`:"damage"|"block"|"draw"|"energy"|"san_damage"|"heal"|"apply_status", `value`:int, `target`:"enemy"|"self"|"all_enemies"}]
- enemy: `id`, `name_key`, `max_hp`(int), `intent_pattern`: [{`op`,`value`}]（循環執行）
- 場景：main menu →（佔位）battle 場景，能切換即可，不做玩法。
- 專案設定：名稱 "Sanity Toll"、視窗 1280x720 可縮放。玩家可見字串一律 `tr(key)`。

## 紀律
測試遵循 /tdd 精神（紅過再綠）；CardDB 依 deep module 原則——對外 API 簡單、驗證邏輯藏內部。GDScript 用 Godot 4 typed 語法。

## 禁止事項
不裝 addon/外部依賴；不做戰鬥邏輯與 UI 美化；不碰 docs/ tools/ .claude/；不 push；不改 schema 欄位名；佔位卡數值不需平衡。

## 回報格式
done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat`
2. 測試實際執行輸出（含變異紅 → 還原綠兩段）
3. 驗收標準逐條對照：達成/未達成/部分達成＋原因
