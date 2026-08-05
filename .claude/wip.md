# WIP — Sanity Toll（更新：2026-08-05 轉向定案，P 波開跑前）

> 新 session 從這份文件接手。共識見 `CLAUDE.md`（已改寫為轉向後定義）+ `docs/adr/`（0006 是轉向決策，取代 0002/0005）。

## 現況快照

- **dev HEAD：`16c1c3b`**（Wave 5a ship-prep merge，已推 remote 驗證），working tree 乾淨，全套測試綠（524 條，皆為舊玩法測試）。
- **轉向已定案（ADR 0006，grilling 九題）**：遭遇事件敘事為主體、卡牌戰鬥完全刪除、HP+SAN 雙資源（SAN 雙面刃）、輪迴記憶技能樹 + 傳承庫、C 先行（1 線 3 結局 25 事件）、雙語同步文案（Mike 審 zh_TW 骨架）、名稱主視覺沿用、Coming Soon 等 C 線驗證過再上、發售目標 10 月初。
- 可沿用資產：美術管線 + 風格錨點、43 張插圖（部分可轉事件插圖）、sfx.gd + 9 支音效、翻譯管線、CardDB 的載入/驗證模式（改造成 EventDB）、export presets + 匯出模板、icon、capsule 全套、RNG 注入與測試紀律。
- 報廢：battle_state/run_state/battle 場景與其測試（P1 刪）、5 張截圖、商店文案（P5 改寫）。

## P 波計畫（轉向後）

1. **P1 事件引擎 + 刪戰鬥（下一步，brief 待寫）**：EventDB（data/events.json schema：id/art/text_key/choices[{text_key, requires{san_min/san_max/item/flag}, effects{hp/san/item/flag/goto}}]）+ EventState 純邏輯（資源/旗標/事件鏈推進/結局判定/RNG 注入）+ 事件卡 UI 場景（大圖 + 文字 + 選項鈕）+ 刪除 battle/run 舊系統與測試。佔位 5 個測試事件。
2. **P2 局外成長**：user:// 存檔持久化（首次！要驗損壞存檔的信任邊界）、殘存記憶結算、技能樹（10~15 節點）+ 傳承庫 + 成就頁 UI。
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
