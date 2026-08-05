# Brief: P1 — 事件引擎 + 刪除戰鬥系統（feature/event-engine）

## 目標
轉向後的新骨架（ADR 0006）：資料驅動的遭遇事件引擎（EventDB + EventState 純邏輯）+ 事件卡 UI + 結局畫面；同波把舊戰鬥系統整套刪除。佔位 5 事件驗證引擎，真內容在 P3。

## 範圍
可動：`src/events/**`（新）、`src/data/event_db.gd`（新 autoload，取代 CardDB 註冊）、`data/events.json`+`data/endings.json`（新）、`scenes/**`（event.tscn/gd、ending.tscn/gd 新；main_menu 接新流程；battle/reward/settlement 刪）、`project.godot`（僅 autoload 換名）、`tests/**`、`translations/strings.csv`（刪舊 key 加新 key，改後 `godot --headless --path . --import` 並 commit .translation）。
刪除清單（連同其 .uid/.import；用精確路徑逐一刪，rm 不加 -rf）：`src/battle/`、`src/run/`、`src/data/card_db.gd`、`scenes/battle.*`、`scenes/reward.*`、`scenes/settlement.*`、`data/cards.json`、`data/enemies.json`、`data/relics.json`、`tests/battle_state_tests.gd`、`tests/run_state_tests.gd`、`tests/content_fill_tests.gd`、`tests/art_wiring_tests.gd`、`tests/scene_smoke_tests.gd`（重寫）、`tools/capture/capture_screens.gd`（舊場景專用，刪，P3 重寫）、strings.csv 的 `card.*`/`enemy.*`/`relic.*`/`ui.battle.*`/`ui.reward.*`/`ui.settlement.*` 列。
不碰：`assets/art/**`（圖全留，P3 當事件插圖池）、`assets/sfx/**`、`scenes/sfx.gd`、`tools/imgen/`、`docs/`、`export_presets.cfg`、capsule 素材。

## Seam（測試邊界）

### EventDB（autoload，模式沿用舊 CardDB：載入/validate/深拷貝 getter/翻譯雙來源驗證）
- `get_event(id)/all_events()/get_ending(id)/all_endings()/validate()/reload()`，getter 回深拷貝。
- **events.json/endings.json 是不受信外部輸入**：schema 驗證見下；壞資料 validate() 報錯不 crash。
- `UI_TRANSLATION_KEYS` 機制沿用（新 ui.event.* key 都要進去）。

### 資料 schema（凍結，P3 內容照此寫）
event：`{id, art(basename 字串可空), text_key, choices:[{id, text_key, requires?, effects?}]}`
- `requires` 鍵白名單：`san_min`/`san_max`(int)、`item`/`flag`/`not_flag`(str)
- `effects` 鍵白名單：`hp`/`san`(int±)、`add_item`/`remove_item`/`set_flag`(str)、`goto`(事件id)/`ending`(結局id)——`goto` 與 `ending` 互斥且至少一個
- validate：id 唯一、goto/ending 目標存在、requires/effects 鍵在白名單、text_key 進翻譯雙來源檢查
ending：`{id, text_key, art?}`

### EventState（`src/events/event_state.gd`，RefCounted 純邏輯，RNG 注入備未來用，禁裸 randi/randf）
- `setup_run(rng, config: Dictionary = {}) -> Array[String]`（config 鍵白名單：`start_hp`/`max_hp`/`start_san`/`max_san`/`start_items`(Array[String])/`entry_event`(str)，未知鍵或非法值進錯誤清單——比照舊 BattleState config 驗證紀律；缺省 hp 70/70、san 50/50、entry 讀 events.json 第一筆）
- `current_event() -> Dictionary`（深拷貝；choices 各附 `visible`/`enabled`/`locked_reason`，gating 規則見下）
- `choose(choice_index: int) -> Dictionary`（`{ok, applied:{...}, outcome}`；非法/disabled/已結束 → `{ok:false, reason}` 且狀態不變）
- 查詢：`hp()/max_hp()/san()/max_san()/items()/flags()/outcome()/encounter_count()`（陣列回拷貝）
- **重複與亂序呼叫矩陣（必實作必測）**：run 已結束再 choose → 拒絕且狀態不變；同一事件 choose 兩次（第二次 index 已換新事件）語意清楚；setup_run 重呼叫 = 完全重置（hp/san/items/flags/count/outcome 全歸零重來）；choose 傳負數/超界 → 拒絕不 crash。

### 規則規格（照此實作；互斥或與現實不符 → 停下 SendMessage 回報）
- **gating**：`san_max` 不滿足（san > san_max）→ 選項**隱藏**（瘋狂洞見，清醒者看不見）；`san_min`/`item`/`flag`/`not_flag` 不滿足 → 選項**顯示但 disabled**，`locked_reason` 給對應翻譯 key（`ui.event.locked_san`/`locked_item`/`locked_flag`）。
- **effects 結算順序**：hp/san 增減（hp 上限 max_hp、下限 0；san 上限 max_san、下限 0）→ item/flag → 轉場（goto/ending）。
- **強制轉場**（在 effects 轉場之前判定）：hp==0 → outcome=`death`（endings.json 必有）；san==0 且當前不在瘋狂線 → 強制 goto `ev_madness_onset`（events.json 必有；flag `in_madness` 自動設起，避免重複觸發）。
- `encounter_count` 每次成功 choose +1。
- **UI（scenes/event.tscn）**：背景（bg/menu.png）+ 事件插圖（`assets/art/events/<art>.png`，art 空或缺檔 → 隱藏不 crash，載入前 ResourceLoader.exists）+ 敘事文字（tr）+ 選項按鈕（disabled 顯示鎖定原因）+ 資源列（HP/SAN/道具數）。**排版守護斷言打在葉節點**（插圖 TextureRect combined_minimum_size ≤ viewport——頂層 Container 在裸 harness 恆 0，教訓已釘）。TextureRect 一律 `expand_mode=EXPAND_IGNORE_SIZE`。音效：選項按下 click、hp 損失 hit、san 損失 san_loss、進結局 victory/defeat（依結局 id 是否 death/madness 系）——`_ready()` 內播放走 sfx.gd 現行 deferred 路徑，勿改回同步。
- **ending.tscn**：結局文字 + 返回主選單。main_menu「開始」→ EventState 新 run 進 event 場景。
- **佔位內容（5 事件 + 3 結局，雙語）**：一條小鏈涵蓋：san_max 洞見選項×1、item gate×1、set_flag+flag gate×1、掉 hp 選項、掉 san 選項、一個正常結局 + death + madness 三結局。文案佔位可陽春（P3 重寫），但雙語齊全走 CSV。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出）——舊測試已刪，新測試接上。
2. `godot --headless --path . --quit-after 2` 無 script error。
3. **變異必紅——逐規則列全**，實跑示範 3 組（★）附紅→綠輸出，其餘表列「規則 → 守它的測試名」且全部逐一實測：
   - ★ san_max 洞見隱藏：拿掉 gate → 高 SAN 也看得到洞見選項的測試紅
   - ★ hp==0 強制 death：拿掉判定 → 紅
   - ★ choose 後狀態不變式（拒絕路徑）：拿掉「disabled 拒絕」→ 鎖定選項可被選中的測試紅
   - 其餘逐條：san_min/item/flag/not_flag 各 gate；hp/san 各 clamp（上下限）；add_item/remove_item/set_flag；goto 推進；ending 落地；san==0 強制瘋狂線 + in_madness 不重複觸發；encounter_count；已結束再 choose 拒絕；setup_run 重置完全；config 未知鍵/非法值；深拷貝（改回傳值不污染內部）；EventDB validate 各 schema 錯誤（goto 目標不存在、requires 白名單外鍵、goto+ending 並存）
4. 翻譯：新 ui.event.* key 進 CSV（en+zh_TW）+ UI_TRANSLATION_KEYS，刪一列既有機制紅（示範一次）；舊 card./enemy./relic./ui.battle. 列已清乾淨（grep 為證）。
5. 刪除完整性：`grep -rn "BattleState\|RunState\|CardDB" src/ scenes/ tests/` 零命中（附輸出）。
6. 整合測試：固定腳本從 setup_run 走到三種結局各一條（正常/death/madness），全走 EventState seam，斷言途中資源與旗標變化。

## 紀律
/tdd。EventDB/EventState 依 deep module 原則。刪除做成獨立 commit（先刪後建或先建後刪皆可，但分開）。變異驗證後 `git diff` 乾淨還原。

## 禁止事項
不碰 assets/art、sfx wav、imgen、docs、export_presets；不做技能樹/存檔/傳承庫（P2）；不寫真實故事內容（P3）；不 push；不動 dev/main；不碰 wip.md。

## 回報格式
done 必附：1. commit 清單 + `git diff --stat dev..HEAD`；2. 3★ 紅→綠實跑輸出 + 其餘表列（標明已實測）+ 整合測試輸出 + 刪除完整性 grep 輸出；3. 驗收逐條對照。
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合。
