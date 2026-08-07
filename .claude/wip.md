# WIP — Sanity Toll
更新：2026-08-07 收斂點 #7（UI 改版波全收合入 dev，demo v2 已交付；下一波：編年史）

## 任務背景與目標

P3《霧港》驗證後的體驗強化循環。UI 改版波（事件卡置中 + 文本擴寫）已完整合入 dev 並重打 demo。已定案待做：編年史（ADR 0007）、輪迴合成制改版（ADR 0008，丙案拆兩波）。

## 已完成

- **dev HEAD `2a1fd4d`**（領先 origin/dev 52 commits，**推前問 Mike**）：UI 改版波整包——羊皮紙事件卡置中、插圖 320px、背景壓暗、Noto Serif TC theme、資源變動文本提示（clamp 實值 + item.<id>.name i18n + 正向/反向雙邊守衛）、25 事件 + 3 結局雙語擴寫（含 review 修正 5 處 + ev_mob MAJOR）。全套測試 dev 綠（663 PASS 量級）。兩輪 review + 複審全過（複審 3 minor：正向守衛已補 4247a0b、whisper_shard 進 backlog、style nit 略）。
- demo v2：build/mac/sanity-toll.zip（201MB，codesign 過；build/mac/ 內有 Mike 昨天解壓的舊 .app，新版要重解壓 zip）。
- worktree / wt / feature 分支全清理，無 agent 在跑。

## 收斂時進行中的工人

無。

## 決策

- 已解：ADR 0007 編年史預寫章節；ADR 0008 輪迴合成制丙案（碎片技能樹 + 傳承合成、imgen 圖示、配方隱藏線索入故事）；ev_dawn_ferry 主文條件中立（折進編年史文案 brief）；ferry_ticket 定名「回程船票／Return Ticket」；text-expand 判斷題裁定保留 6 條（電車/驗屍者/酒保在場/秒針已標記/發狂線時刻/教堂鐘）。
- 尚未明朗：選項按鈕寬度（置中縮排 vs 同文字欄寬，Mike 看 demo v2 再定）；碎片經濟數值與傳承合成配方 × 線索埋點對應表（輪迴波動工前先探路）。

## 下一步（依序）

1. **Mike 玩 demo v2**：驗事件卡新排版 + 擴寫文案 + 資源提示（順便看按鈕寬度要不要改）。
2. **編年史波**（不必等 1）：engine 工人（data/chapters.json：段落綁事件 id、解鎖=到過事件/達成結局；SaveStore 加已訪事件集合，舊檔相容；閱讀場景套 game_theme + meta 入口鈕）→ 完了接 opus 文案工人（4~6 章雙語 + ev_dawn_ferry 主文條件中立修正 + 劇本檔同步）。兩工人同檔有序不平行。走 /feature-flow 開 feature/chronicle。
3. 輪迴改版波 1（碎片技能樹）/波 2（傳承合成）：動工前先探路（碎片掉落公式、配方表、線索埋點），解完才拆任務。

## 流程備忘（給接手的大腦）

- git 一律 `git -C <絕對路徑>`（cd 殘留釀過兩次事故）；TaskList 看不到 mailbox 工人，TaskStop 用名字；主 checkout 落檔用 Bash heredoc（背景 Write 守衛）。
- 新 worktree 首次 --import；.translation 二進位合併必衝突，解法=合併後 CSV 重生再 git add；驗收親跑 + 抽工人沒做的變異；FAIL 走 stderr 要 2>&1。
- demo 打包流程：git apply .claude/mac-demo-preset.patch → --export-pack → 中立目錄 export_smoke → --export-release → git apply -R。
- 派子代理帶「SendMessage 回 main（帶 summary），idle 不算回報」句式。
- 低優先 backlog：**item.<id>.name 註冊清單改由 data/ 自動推導（複審建議，whisper_shard 是第六個 run 道具 id 未註冊）**；event_db.gd:42 死引用；M2/N6；N4；N7/N8；imgen 三洞；capture_screens.gd 不存在（要不要補作待 Mike）。

## 時程

Mike 驗 demo v2 → 編年史波 → 輪迴波 1/2（含 P4 平衡）→ Coming Soon ≥2 週 → 發售目標 10 月初。
