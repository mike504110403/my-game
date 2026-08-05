# WIP — Sanity Toll（更新：2026-08-05 收斂點 #3）

> 新 session 從這份文件接手；Mike 喊「繼續」= 從「接手順序」第一條做起。共識見 `CLAUDE.md` + `docs/adr/`（0006 轉向）。

## 接手順序（依序做，別跳）

1. **收完 P2b 整合債 #3**：`feature/meta-wiring` HEAD `c013d42` 是**紅色 WIP**（收斂時中斷）。狀態：方案 A（MemoryTree/HeirloomVault 拆 validate_data()/validate_translations()，比照 EventDB）做到一半——heirloom_vault 已拆、**memory_tree.gd 還沒拆**（4 條紅測試都在等它）、main_menu 三重閘門與 gate 測試、export_smoke 三模組斷言已先寫好。重派工人（或喚醒 meta-wiring-worker）從此續作：補 memory_tree 拆分 → 全綠 → 變異（把 translations 檢查併回 validate_data → export_smoke 中立目錄必紅）→ 正式 commit。
2. **P2b 全量驗收**（工人先前回報在 c013d42 的 parent 917eb74，含 10 commit 全內容）：親跑全套 + export_smoke（中立目錄！repo 內跑會被哨兵攔）+ 自做變異抽查（先前 3★ 是結算寫入/開局套用/insight_always；抽別的，例如 peek 扣 charge 或 grant 去重）→ code-reviewer（prompt 必帶「SendMessage 回 main 帶 summary，idle 不算回報」句式）→ 修正輪若有 → merge dev。**merge 衝突預告**：translations 的 .translation 二進位必衝突——合完 CSV 後刪掉兩個 .translation 再 `--import` 強制重編（Godot 只認 CSV hash，直接蓋檔它不察覺，本專案踩過）。
3. **P3 轉錄工人**：素材全在 dev——劇本 `docs/story/c-line-script.md`（25 事件雙語 + 機制標注 + 文末轉錄注意事項）、插圖 `assets/art/events/`（25 張，manifest-events.json 可重生）。brief 要點：劇本機械轉錄成 events.json/endings.json/strings.csv（轉錄規則在劇本檔頭）、接 art 欄位、`--import` 補 .import 全 commit、**reachability 窮舉重跑**（三結局預設開局可達、ending_calm 最短路徑預期 ≥6、洞見至少一處窮舉內可見——閾值要按新內容實測後定案寫死）、SAN 總帳對照劇本；沿用全部既有 brief 紀律（張力回報、變異逐規則、export_smoke）。
4. **P3 關卡：Mike 玩《霧港》demo**（mac 打包流程見下方備忘）→ 手感回饋 → 過了才進 P4（擴 A 規模）。

## 現況快照

- **dev**：docs/story 劇本兩份 + 25 張事件插圖已 commit；與 origin 同步狀態見 git（收斂時已推）。全套測試在 dev 綠。
- **feature/meta-wiring**：`c013d42` 紅 WIP（如上）；其 parent `917eb74` 之前的 10 commit 是完整已自驗的 P2b 主體（工人回報含 3★ 變異與 export_smoke PASS 證據，但**未經大腦驗收與 review**）。
- 工人/reviewer 全收掉，無 agent 在跑。美術 API 累計約 $3.2。
## P 波計畫（轉向後）

1. ~~P1 事件引擎 + 刪戰鬥~~ ✅ 完成（brief: p1-event-engine + -fix）：EventDB（data/events.json schema：id/art/text_key/choices[{text_key, requires{san_min/san_max/item/flag}, effects{hp/san/item/flag/goto}}]）+ EventState 純邏輯（資源/旗標/事件鏈推進/結局判定/RNG 注入）+ 事件卡 UI 場景（大圖 + 文字 + 選項鈕）+ 刪除 battle/run 舊系統與測試。佔位 5 個測試事件。
2. ~~P2a 局外成長核心邏輯~~ ✅ 完成（brief: p2a-meta-core）。**P2b 接線 + UI（下一步，brief 待寫）**，reviewer 清單七條照收：(1) SaveStore.load() 跨欄位違規改可修復（丟違規 equipped 項保進度，勿全損）；(2) P1 結局 id `death`→`ending_death` 對齊 + 刪 heirloom_vault.gd:162 的 death 逃生門；(3) MemoryTree/HeirloomVault.validate() 接啟動閘門（比照 main_menu 的 validate_data）；(4) translation_check 與 event_db 抽共用 + meta 側補格式符檢查；(5) loader 重複/SaveData 型別重構判斷題；(6) EventState 結算掛鉤（run 結束→記憶點/傳承品→存檔）+ 技能樹/傳承庫/成就頁 UI + 開局套用 aggregate 效果；(7) ev_finale.grapple 是 S3 測試樁（被 accept 支配是已知，P3 重寫時處理）。
3. **P3 C 線內容**：線骨架（給 Mike 審）→ 25 事件雙語文案 + 事件插圖批次（imgen）→ **Mike 驗證 demo**（手感關卡，不過就回 P1/P3 調）。
4. **P4 擴 A 規模**（驗證過才動）：3 線／60~80 事件／6~8 結局 + 平衡。
5. **P5 商店重置 + 發佈**：文案改寫、新截圖、Coming Soon（≥2 週）、上傳、發售（目標 10 月初）。

## Mike 待辦

- [ ] 等 Valve 審核信，過了通知大腦建 App/AppID（不受轉向影響）
- [ ] DeeVid 自行取消訂閱

## 流程備忘（給接手的大腦）

- 驗收必親跑測試 + 自己做變異抽查；reviewer/worker prompt 回報段必帶「SendMessage 回 main（帶 summary）」句式。
- brief 模板（`~/.claude/skills/brief/SKILL.md`）已累積多條本專案教訓：變異逐規則列全、規格欄位先對照真實 schema、禁止事項互斥檢查、狀態機列重複/亂序呼叫矩陣、UI 排版斷言（combined_minimum_size ≤ viewport 要斷在葉節點——頂層 Container 在裸 harness 恆 0）、存在性檢查用執行期同判準（ResourceLoader 非 FileAccess）。
- `_ready()` 內播音效必須走 sfx.gd 的 deferred 路徑（已修好，勿回退成同步 add_child）。
- 低優先 backlog：imgen 測試三洞、style-calibration.md 改寫、capture_screens.gd 被打進 pck（exclude_filter 排除）。

## 時程

C 線 MVP 約 1~1.5 週（P1–P3）→ Mike 驗證 → A 規模 1~2 週（P4）→ Coming Soon ≥2 週 → 發售目標 10 月初。
