# Brief: Wave 3 — Run 結構（feature/run-structure）

## 目標
完整可玩的 run：線性 9 場遭遇（8 一般 + Boss）、戰後獎勵三選一（含 SAN 規則 2 瘋狂卡混入）、4 顆遺物、run 勝敗結算回主選單。含排定的 BattleState 重構（先重構再蓋新功能）。結構決策見 `docs/adr/0005-linear-run-structure.md`。

## 範圍
可動：`src/run/**`（新）、`src/battle/battle_state.gd`（重構 + config 注入）、`src/data/card_db.gd`（新增 relics 載入/驗證，比照 cards/enemies 既有模式；UI_TRANSLATION_KEYS 增項）、`data/relics.json`（新）、`data/enemies.json`（**僅新增一筆 boss**，既有三筆除 deep_one 說明的情況外不動）、`scenes/**`（battle 接線、新獎勵/結算場景、main_menu 開始鈕接 run 流程）、`tests/**`、`translations/strings.csv`（新 key 需 en+zh_TW，改後重跑 `godot --headless --path . --import` 並一起 commit）。
不碰：`data/cards.json`、`tools/`、`docs/`、`.claude/`、`project.godot`（CardDB autoload 已存在，不需新 autoload；RunState 由場景持有傳遞）。

## Seam（測試邊界）

### 先做的重構（Phase 0，重構完既有全套測試必須原樣全綠再往下）
- `battle_state.gd`：玩家/敵人平行欄位收成內部 `Combatant`（hp/max_hp/block/strength/vulnerable_turns）；傷害結算與 san_damage 兩處重複碼抽共用；`_scan_card_statuses` 對非 dict 條目改成與敵人側一致（進錯誤清單）；敵方 intent 執行**新增支援** `block`（加自身 block，玩家攻擊時真的吸收——deep_one 第三步從此生效；**敵方 block 於每次敵方行動開始時歸零**，與玩家 block 在自己回合開始歸零對稱）與 `apply_status`（一律作用於敵人自身，需顯式 status，白名單同卡牌）。既有測試「棄手牌 id 全消失」斷言改為只留 discard 增量斷言（重複卡出現時前者會偽紅）。
- `BattleState.setup` 簽名擴為 `setup(enemy_id: String, rng: RandomNumberGenerator, config: Dictionary = {}) -> Array[String]`。config 鍵（全 optional，缺省 = 現行為）：`deck: Array[String]`（本場牌組，取代「全非 madness 卡」預設；仍逐卡掃 status 白名單）、`start_hp: int`、`start_san: int`、`start_strength: int`（開場玩家 strength）、`first_turn_bonus_energy: int`（僅第一回合能量加成）。config 內未知鍵 → setup 錯誤清單（信任邊界，不得 crash）。

### RunState（`src/run/run_state.gd`，RefCounted 純邏輯，RNG 注入，不依賴場景節點）
- `setup_run(rng: RandomNumberGenerator) -> Array[String]`（錯誤清單；起始牌組 = 全非 madness 卡各 1；hp 70/san 50）
- `encounter_index() -> int`（1 起算）／`total_encounters() -> int`（回 9）／`current_enemy_id() -> String`／`is_boss_encounter() -> bool`
- `begin_battle() -> BattleState`（依 run 當前 hp/san/牌組/遺物效果組 config 呼叫 setup；回 null 表示 setup 失敗並可查 `last_errors()`）
- `settle_battle(battle: BattleState) -> Dictionary`（battle 必須已分勝敗；回寫 hp/san 到 run、判定 run_outcome、victory 時產出 `{rewards: Array[Dictionary](3 張卡深拷貝), relic_granted: String}`）
- `choose_reward(index: int) -> Dictionary`（0–2 加該卡入牌組、-1 跳過；非法回 `{ok:false, reason}`）
- `advance() -> void`（進下一場；未 settle/未選獎勵前呼叫回錯誤，用回傳值不用 crash）
- 查詢：`player_hp()`／`player_san()`／`deck_ids() -> Array[String]`（拷貝）／`relics() -> Array[String]`／`run_outcome() -> String`（"ongoing"|"victory"|"defeat"）
- 測試入口不變：`godot --headless --path . -s res://tests/run_tests.gd` 末行 `ALL TESTS PASSED`。

## 規則規格（照此實作，不可自行發明；規則互斥或無法同時滿足時，停下用 SendMessage 回 main 回報，不得自行取捨）
- **遭遇串**：第 1–8 場從非 boss 敵池（現有 3 隻）均勻 RNG 抽（允許重複）；第 9 場固定 boss。
- **Boss（新增至 enemies.json）**：id `abyssal_high_priest`、max_hp 90、intent_pattern `[{op:damage,value:8},{op:apply_status,value:1,status:"strength"},{op:san_damage,value:3},{op:damage,value:10}]`；name_key/desc 進翻譯表（en：Abyssal High Priest／zh_TW：深淵祭司）。
- **跨場延續**：hp/san 由 settle_battle 從 BattleState 回寫；block/strength/vulnerable 不延續；戰間無自動回血/回 SAN（遺物除外）。
- **獎勵（SAN 規則 2 在此實作）**：勝利後 3 個獎勵槽，各槽先從非 madness 卡池均勻抽（允許重複）；每槽獨立以機率 `p = (50 - 當前san) / 50 * 0.5` 改抽隨機 madness 卡（SAN 滿 → p=0；SAN 0 → p=0.5）。可跳過（不加卡）。Boss 勝利不出獎勵，直接 run victory。
- **遺物**（data/relics.json，4 筆，id/name_key/desc_key/effect{op,value}）：
  1. `blood_amulet`（op `max_hp`，value 10）：取得時 max_hp +10、當前 hp 同加（run 層生效，之後每場 config 的 start_hp 上限隨之變 80——BattleState 的 max_hp 也要能由 config 帶入：config 增鍵 `max_hp: int`）
  2. `ritual_dagger`（op `start_strength`，value 1）：每場開場 strength +1
  3. `censer_of_calm`（op `san_after_battle`，value 3）：每場勝利 settle 時 san +3（不超過 50）
  4. `obsidian_heart`（op `first_turn_energy`，value 1）：每場第一回合能量 +1
  發放：第 3、6 場**勝利後**各隨機發 1 顆未持有（settle_battle 回傳 relic_granted）；效果可疊加不同遺物，同顆不重複發。relics.json 是外部輸入不受信：CardDB 比照 cards 驗 schema（id/name_key/desc_key 非空字串、effect.op 在上述四值白名單、value 為 int），壞資料 validate() 要報錯不 crash。
- **run 勝敗**：任何一場 defeat → run defeat；第 9 場 victory → run victory。結算畫面（victory/defeat 各自文案）→ 返回主選單。
- **UI**：main_menu「開始」→ 建 RunState 進第一場戰鬥；battle 場景頂部加 run 進度（第 N/9 場）；勝利後跳獎勵畫面（3 張卡顯示名稱+敘述+費用，1 個跳過鈕），選完進下一場；遺物取得時在獎勵畫面顯示；結算畫面顯示勝/敗與返回鈕。所有玩家可見字串走 tr()，新 key 同步 strings.csv（en+zh_TW）與 UI_TRANSLATION_KEYS（含新意圖文字：敵方 block/buff 意圖）。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出）；Phase 0 重構完成當下既有測試也要全綠一次（附輸出，證明重構無行為變更）。
2. `godot --headless --path . --quit-after 2` 無 script error。
3. **變異必紅——逐規則列全（每條規則的可觀察後果各至少一測）**，實跑示範 3 組（標 ★）附紅→綠輸出，其餘表列「規則 → 守它的測試名」，全部逐一實測過：
   - ★ 敵方 block intent 生效：拿掉敵方 block 執行 → deep_one 場玩家攻擊傷害測試紅
   - ★ SAN 規則 2 混入公式：拿掉 madness 改抽（或把 p 釘成 0）→ 低 SAN 固定 seed 獎勵含 madness 的測試紅
   - ★ 遺物 first_turn_energy：拿掉 config 的 first_turn_bonus_energy 生效 → 紅
   - 敵方 apply_status(strength) 生效（敵後續攻擊 +1）；獎勵非 madness 池（SAN 滿時 3 槽皆非 madness）；choose_reward 加卡入牌組且**次場 begin_battle 的牌組含新卡**；跳過不加卡；hp/san 跨場延續（第 2 場開場 hp = 第 1 場結束 hp）；censer 戰後 +3 san 有 cap；blood_amulet max_hp 與當前 hp 同加且次場上限 80；ritual_dagger 開場 strength；遺物第 3/6 場發放且不重複；boss 在第 9 場且勝利 → run victory；任一場 defeat → run defeat；advance 未選獎勵先呼叫回錯誤；config 未知鍵進 setup 錯誤
4. 新增翻譯 key 枚舉全部消費者：CSV（en+zh_TW）與 UI_TRANSLATION_KEYS 同步，刪一列 CSV 既有機制要紅（示範一次）。
5. 整合測試：固定 seed 完整 run 至 victory（含至少一次獎勵選卡、一次跳過、兩顆遺物入手，斷言末態 hp/san/牌組數/遺物清單）與完整 run 至 defeat 各一條，全走 RunState seam。

## 紀律
/tdd（紅過再綠）。Phase 0 重構獨立 commit（重構不混功能）。RNG 一律注入，禁裸 randi()/randf()。GDScript typed。變異驗證做完 `git diff` 確認生產碼乾淨還原。規則互斥、brief 與現實不符（如引用的欄位/檔案不存在）→ 停下回報，不自行取捨。

## 禁止事項
不做節點地圖、商店、休息點、meta 進度（run 外成長）；不做美術（文字佔位）；不改 cards.json；不動 SAN 規則 1&3 的既有行為；不 push；不動 dev/main；不碰 `.claude/wip.md`。

## 回報格式
done 時必附，缺一視同未完成：
1. commit hash 清單 + `git diff --stat dev..HEAD`
2. Phase 0 重構後全綠輸出；3 組★變異紅→綠實際輸出 + 其餘表列（每條標明已實測）；整合測試輸出；`--quit-after 2` 輸出
3. 驗收標準逐條對照：達成 / 未達成＋原因
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合——只結束回合我收不到內容。
