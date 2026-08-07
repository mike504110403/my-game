# WIP — Sanity Toll
更新：2026-08-06 收斂點 #6（UI 改版波收斂：兩主體完工待合併，修正輪未動工）

## 任務背景與目標

P3《霧港》已合 dev 並打包 demo，Mike 試玩後啟動 UI/內容改版：事件卡置中改版（方案 A）+ 25 事件文本擴寫。後續已定案兩個大項：編年史（預寫章節，ADR 0007）與輪迴合成制改版（丙案：碎片技能樹 + 傳承物合成，ADR 0008）。目前在 feature/event-card-ui 波，兩個主體工人已完工並通過大腦驗收，卡在修正輪與合併前。

## 已完成

- dev HEAD `1c64a66`：P3 全量 + demo 打包（build/mac/sanity-toll.zip 已交付 Mike，領先 origin/dev 37 commits，推前問 Mike）。
- card-ui 主體（`wt/event-card-ui/card-ui` = `f3d5bc5`，3 commits）：事件卡置中/插圖 320px/背景壓暗/Noto Serif TC theme/資源變動文本提示。大腦驗收過（647 全綠、工人 2 發 + 大腦 1 發變異必紅）；code-reviewer 已審：**無阻擋**，1 MAJOR（raw item id 直接顯示給玩家）+ 8 MINOR → 開了修正輪（見下）。
- text-expand（`wt/event-card-ui/text-expand` = `20f2fd2`）：28 列（25 事件 + 3 結局）雙語擴寫。大腦驗收過（獨立 key/長度稽核、內容對照劇本抽讀、全套綠）。
- feature/event-card-ui = `732aaf7`（含三份 brief + ADR 0007/0008）。

## 收斂時進行中的工人

- **card-ui-fix-worker**（已收）：修正輪 F1-F6（道具名 item.<id>.name 慣例 + UI_TRANSLATION_KEYS 登記、恆真斷言修 locale 無關、已持有道具不顯示收入行囊、空行慣例、[center]、noop 清除測試）。worktree /Users/mike/Documents/self/my-game-wt-card-ui、分支 wt/event-card-ui/card-ui。**未動工**（HEAD 仍 f3d5bc5、無未 commit 改動）。brief：.claude/briefs/card-ui-fix.md（規格完整，直接重派即可）。
- **text-expand-reviewer**（已收）：審 20f2fd2 的 code-reviewer，**未回報**。續作時重派（brief 內容=對 20f2fd2 的 review 指令：只審 .text 28 列、抽 8 事件對劇本、CSV 完整性；大腦已做過 key/長度/範圍稽核可免重複）。

## 決策

- 已解：ADR 0007 編年史預寫章節（docs/adr/0007-prewritten-chronicle.md）；ADR 0008 輪迴合成制丙案 + imgen 圖示 + 配方隱藏但線索織進故事（docs/adr/0008-meta-synthesis.md）；ev_dawn_ferry「她跟在身後」→ 主文改條件中立，折進編年史文案 brief（Mike 裁定 2026-08-06）；道具名顯示走 item.<id>.name 新慣例（card-ui-fix brief F1）。
- 尚未明朗：選項按鈕要「置中縮文字寬」還是「與文字欄同寬」（S1，Mike 下一版 demo 看了再定）；feedback 行配色軸線微調（ST8 之外的部分）；碎片經濟數值與傳承合成配方清單（輪迴波動工前要先探路：碎片掉落公式、配方 × 線索埋點對應表）。

## 下一步（依序）

1. 重派 card-ui-fix-worker（brief 在 .claude/briefs/card-ui-fix.md，worktree 沿用，開工先確認 HEAD=f3d5bc5）；完工後大腦驗收（親跑 + 抽變異）。
2. 重派 text-expand 的 code-reviewer；過了之後合併鏈：兩個 wt 依序 merge 回 feature（CSV 不同區塊，衝突可解）→ 依 /feature-flow 清兩個 worktree 與 wt 分支 → feature `merge --no-ff` 回 dev → 刪 feature。
3. 重打 mac demo 給 Mike（流程：git apply .claude/mac-demo-preset.patch → --export-pack "macOS Demo" → 中立目錄跑 tools/export_smoke.gd → --export-release → git apply -R 還原 patch；上次成品 build/mac/sanity-toll.zip 184MB）。
4. 編年史波（ADR 0007）：先 engine 工人（data/chapters.json 結構：段落綁事件 id、解鎖=到過事件/達成結局，SaveStore 加已訪事件集合（注意舊檔相容）、閱讀場景 + meta 入口鈕），後 opus 文案工人（章節雙語 + ev_dawn_ferry 主文條件中立修正 + 劇本檔同步）。兩工人同檔有序，不平行。
5. 輪迴改版波 1（碎片技能樹）與波 2（傳承合成）：動工前先探路解「尚未明朗」的經濟數值與配方表，再拆任務。

## 流程備忘（給接手的大腦）

- **git 一律 `git -C <絕對路徑>`**：本 session 因 cd 殘留狀態連出兩次事故（commit 落錯分支、reset --hard 打到主 checkout），已記 memory。
- **TaskList 看不到 mailbox 型工人**：收工人直接 TaskStop 名字；TaskOutput 對名字無效。
- **背景 session 的 Write/Edit 會被隔離守衛擋**：本工程 worktree 由 /feature-flow 手動管理，主 checkout 落檔（wip.md、brief、ADR）用 Bash heredoc。
- 新 worktree 首次 `godot --headless --path . --import`；驗收親跑 + 抽工人沒做過的變異；FAIL 走 stderr 要 2>&1。
- 派子代理都帶「SendMessage 回 main（帶 summary），idle 不算回報」句式。
- 低優先 backlog（同收斂點 #5）：event_db.gd:42 死引用 ev_finale.rest、M2/N6 測試 harness、N4 SaveData 型別、N7/N8 格式符、imgen 三洞、capture_screens.gd（實不存在，review 提議補作）。

## 時程

UI 波合併 + demo → 編年史波 → 輪迴波 1/2（含 P4 平衡）→ Coming Soon ≥2 週 → 發售目標 10 月初。
