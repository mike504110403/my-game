# Brief: P2a — 局外成長核心（feature/meta-core，純邏輯，不碰 P1 檔案）

## 目標
輪迴局外成長的三個純邏輯模組 + 資料：存檔持久化（首次！）、記憶技能樹、傳承戰利品庫。**不做 UI、不接 EventState**（P2b 的事）；本波所有模組獨立可測。

## 範圍
可動：`src/meta/**`（新）、`data/skill_tree.json`、`data/heirlooms.json`（新）、`tests/meta_*_tests.gd`（新）+ `tests/run_tests.gd`（僅加接線行）、`translations/strings.csv`（新 key 加在檔尾，en+zh_TW；改後 --import 並 commit .translation）。
不碰：`src/events/**`、`src/data/event_db.gd`、`data/events.json`/`endings.json`、`scenes/**`、其他一切。（P1 修正輪正在別的分支動這些檔，嚴禁重疊。）

## Seam（測試邊界）

### SaveStore（`src/meta/save_store.gd`，static/RefCounted）
- 檔案 `user://sanity_toll_save.json`；**存檔是不受信外部輸入**（玩家可能手改/損壞）。
- schema v1：`{version:1, memory_points:int≥0, purchased:{node_id:bool}, heirlooms:[id], equipped:[id], runs_completed:int≥0}`
- `load() -> Dictionary`（檔案不存在 → 全新預設；JSON 壞/型別錯/version 不認得 → **把壞檔改名 `.corrupt` 保留**、回全新預設、push_error 不 crash）
- `save(data: Dictionary) -> bool`（**原子寫**：寫 tmp 再 rename；寫入前用與 load 相同的 schema 驗證，非法資料拒存回 false）
- `reset() -> void`（測試/除錯用）
- 測試不得污染真使用者存檔：路徑要可注入（constructor 或 static 可覆寫路徑），測試用 `user://test_*.json` 並清理。

### MemoryTree（`src/meta/memory_tree.gd`，RefCounted）
- 吃 skill_tree.json（經新的輕量 loader 或直接 FileAccess+驗證——比照 EventDB 的驗證紀律但不依賴它）。
- node schema：`{id, name_key, desc_key, cost:int>0, requires:[node_id], effect:{op, value:int}}`；effect.op 白名單：`max_hp`/`max_san`/`item_slot`/`foresight`/`insight_always`。validate：id 唯一、requires 目標存在、無環、op 白名單。
- `can_buy(id, save) -> Dictionary {ok, reason}`（點數夠、requires 全買過、未重複買）
- `buy(id, save) -> Dictionary`（成功扣點寫入 purchased；失敗回 {ok:false, reason} 且 save 不變）
- `aggregate_effects(save) -> Dictionary`（已購節點效果彙總：{max_hp_bonus, max_san_bonus, item_slots, foresight_charges, insight_always:bool}）
- **呼叫矩陣**：同節點 buy 兩次 → 第二次拒絕不重複扣點；點數不足 → 拒絕不變；requires 未滿 → 拒絕。

### HeirloomVault（`src/meta/heirloom_vault.gd`，RefCounted）
- 吃 heirlooms.json：`{id, name_key, desc_key, source_ending:str, effect:{op, value}}`；op 白名單：`max_hp`/`max_san`/`start_san_bonus`/`start_item`（value 為 item id 時 effect 寫 `{op:"start_item", item:str}`——此 op 例外用 item 鍵）。validate 比照。
- `grant_for_ending(ending_id, save) -> Array[String]`（該結局對應且未持有的全給，寫入 heirlooms，回新獲得清單；重複結局不重複給）
- `can_equip(id, save, slots:int) -> {ok, reason}`／`equip(id, save, slots)`／`unequip(id, save)`（未持有拒絕、超過 slots 拒絕、重複裝備拒絕）
- `aggregate_equipped(save) -> Dictionary`（已裝備效果彙總，形狀同 MemoryTree）

### 記憶點結算（`src/meta/memory_points.gd` 或併入 SaveStore 旁，純函式）
- `points_for_run(encounter_count:int, ending_id:String, ending_tone:String) -> int` = `encounter_count + (5 若 ending_id 非空) + (5 若 tone=="good")`，負數輸入 clamp 0。

## 資料內容（本波定稿，P2b 直接用）
- skill_tree.json **12 節點**（雙語 name/desc）：三條小枝——體魄枝（max_hp+5/+5/+10，cost 8/12/20）、心智枝（max_san+5/+5/+10，cost 8/12/20）、輪迴枝（item_slot+1 cost 15、foresight+1 cost 18、foresight+1 cost 25、insight_always cost 40）；requires 枝內線性。
- heirlooms.json **3 件**（對應現有三結局，雙語）：`pallid_mask`（source: ending_calm，max_san+5）、`grave_frost`（source: ending_death，max_hp+5）、`spiral_sigil`（source: ending_madness，start_san_bonus−5 但 effect 另加 `{op:"start_item", item:"whisper_shard"}`——瘋狂的紀念品：開局低 SAN 但帶洞見道具）。※ spiral_sigil 需要兩個 effect → heirlooms schema 的 effect 改為 `effects: [..]` 陣列（單件多效果），validate 對陣列逐項驗。

## 驗收標準（可執行）
1. 全套測試綠（附輸出）。2. `--quit-after 2` 無 error。
3. **變異必紅——逐規則列全**，實跑示範 3 組（★）附紅→綠，其餘表列且逐一實測：
   - ★ 存檔損壞 fallback：拿掉壞檔處理 → 壞 JSON 測試紅（含 `.corrupt` 改名斷言）
   - ★ buy 重複購買拒絕：拿掉 purchased 檢查 → 紅
   - ★ 原子寫：save() 改直寫目標檔 → 「tmp+rename」守護測試紅（斷言寫入過程不存在半成品目標檔——可用 save 前放壞目標檔驗 rename 語意，或斷言 tmp 路徑曾存在）
   - 其餘：schema 驗證各類（version 不認得、points 負數、purchased 非 dict…逐條列不用「各」）；can_buy 三種拒絕；aggregate_effects 各 op；grant 重複結局不重複給；equip 超 slots/未持有/重複；points_for_run 三個組成分量（encounter/ended/tone）逐一；MemoryTree validate（環檢測、requires 不存在、op 白名單外）；HeirloomVault validate（effects 陣列逐項、source_ending 格式）；路徑注入（測試沒碰真存檔路徑）
4. 翻譯：新 key 進 CSV+（此波無 UI_TRANSLATION_KEYS 消費者——skill/heirloom 的 name/desc key 驗證寫進各自 loader 的 validate，比照 EventDB 雙來源紀律），刪一列示範紅。
5. 呼叫矩陣逐條測過。

## 紀律
/tdd。三模組依 deep module 原則。**你在 git worktree 隔離環境工作**（主 repo 有另一工人）：worktree 內第一次跑測試前先 `godot --headless --path . --import`。變異驗證後乾淨還原。

## 禁止事項
不碰 src/events、scenes、event/ending 資料；不做 UI；不接 EventState（結算掛鉤是 P2b）；不 push；不動 dev/main；不碰 wip.md。

## 回報格式
done 必附：commit 清單 + `git diff --stat dev..HEAD`、3★ 紅→綠輸出 + 其餘表列（標明已實測）、驗收逐條對照。
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）主動送出完整報告**——idle 通知不算回報；未獲回應就重送並標明重送。不要只結束回合。
