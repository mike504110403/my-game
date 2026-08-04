# Brief: Wave 2 — 戰鬥核心 loop（feature/battle-core）

## 目標
可玩的單場戰鬥：回合制出牌、能量、抽/棄循環、敵人意圖、SAN 規則 1&3、勝敗判定。邏輯與 UI 分離，邏輯層 headless 可測。

## 範圍
可動：`src/battle/**`（新）、`scenes/battle.gd`、`scenes/battle.tscn`、`tests/**`、`translations/strings.csv`（加 UI key 後需重跑 `godot --headless --path . --import` 更新 .translation 並一起 commit）、`src/data/card_db.gd` **僅允許**在 `UI_TRANSLATION_KEYS` 加項目。
不碰：`data/*.json`（14 張佔位卡夠用）、`tools/`、`docs/`、`.claude/`、`scenes/main_menu.*`、`project.godot`。

## Seam（測試邊界）
1. `BattleState`（`src/battle/battle_state.gd`，RefCounted 純邏輯，不依賴場景節點，RNG 由外部注入）：
   - `setup(enemy_id: String, rng: RandomNumberGenerator) -> Array[String]`（錯誤清單，空=成功；卡牌/敵人資料讀 CardDB）
   - `play_card(hand_index: int) -> Dictionary`（結果事件；非法動作回 `{ok:false, reason}`，不得 crash）
   - `end_turn() -> Dictionary`（敵人行動 + 新回合開始的事件摘要）
   - 查詢：`hand()` / `energy()` / `player_hp()` / `player_san()` / `player_block()` / `enemy_hp()` / `enemy_intent()` / `deck_count()` / `discard_count()` / `outcome()`（"ongoing"|"victory"|"defeat"）
2. 測試入口不變：`godot --headless --path . -s res://tests/run_tests.gd` 末行 `ALL TESTS PASSED`。

## 規則規格（照此實作，不可自行發明）
- 玩家：max_hp 70、max_san 50、每回合能量 3、回合開始抽至 5 張、回合結束棄全部手牌、牌庫抽空時洗回棄牌堆、block 於自己回合開始歸零。
- 起始牌組：cards.json 全部非 madness 卡各 1。
- effects 七個 op 全部實作：`damage`（先扣 block 再扣 hp）、`block`、`draw`、`energy`、`san_damage`（扣玩家 san）、`heal`（不超過 max_hp）、`apply_status`。
- `apply_status` 僅支援 `strength`（自身攻擊每層 +1，永久）與 `vulnerable`（目標受傷 +50%，持續 value 回合）；`setup()` 掃描牌組與敵人資料，遇到白名單外的 status 名 → 進錯誤清單（信任邊界：CardDB 只驗 schema，執行期語意由 BattleState 自驗，不得 crash）。
- SAN 規則 1：打出 `san_cost>0` 的卡先扣 SAN（不足仍可打，扣到 0 為止）。
- SAN 規則 3：SAN==0 時每回合開始隨機棄 1 張手牌（走注入的 RNG，seed 可重現）。
- 敵人：`intent_pattern` 循環執行；op 支援 `damage`（先扣玩家 block）與 `san_damage`。
- 勝敗：敵 hp≤0 → victory；玩家 hp≤0 → defeat。SAN 規則 2（獎勵混瘋狂卡）屬 Wave 3，本輪不做。
- UI（scenes/battle）：顯示玩家 HP/SAN/能量/block、敵人 HP+下回合意圖、手牌按鈕出牌（含費用、打不出時 disabled）、End Turn 按鈕、勝敗顯示 + 返回選單。所有玩家可見字串 `tr()`。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出）。
2. `godot --headless --path . --quit-after 2` 無 script error。
3. **變異必紅——枚舉全部同類方法**：七個 effect op **各自**至少一條測試。逐一把該 op 的處理拿掉對應測試必須紅——實跑示範 2 組（damage、apply_status）附紅→綠輸出，其餘 5 組表列「op → 守它的測試名」。另各附一組紅→綠：(b) 拿掉 block 歸零；(c) 拿掉 san_cost 扣減；(d) 拿掉 SAN==0 隨機棄牌；(e) 拿掉洗牌回收。全部在文件指定指令下成立，不依賴未寫進本 brief 的步驟。
4. **新增 ui.* key 枚舉全部消費者**：每個新 key 同步進 `strings.csv`（en+zh_TW）與 `UI_TRANSLATION_KEYS`；刪其中一列 CSV 測試要紅（既有機制，示範一次）。
5. 整合測試：固定 seed 從 `setup()` 打到分出勝敗（≥3 回合），斷言事件序列與末態一致（victory 與 defeat 各一條，可用不同敵人/seed 達成）。

## 紀律
/tdd（紅過再綠）。BattleState 依 deep module 原則：對外方法少、回合機與效果解讀藏內部。RNG 一律經注入的 `RandomNumberGenerator`，禁用裸 `randi()`/`randf()`。GDScript typed。

## 禁止事項
不做地圖/獎勵/遺物/meta 進度（Wave 3）；不做美術（佔位文字即可）；不改 card schema；不動 CardDB 既有邏輯（僅 UI_TRANSLATION_KEYS 增項）；不 push；不碰 `.claude/wip.md`。

## 回報格式
done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat`
2. 變異紅→綠實際輸出（3 示範 2 組 + 其餘表列、b–e 各一組、4 一組）+ 整合測試輸出
3. 驗收標準逐條對照
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合——只結束回合我收不到內容。
