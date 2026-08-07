# WIP — Sanity Toll
更新：2026-08-07 收斂點 #9（輪迴波 1 全收合入 dev，demo v3 已交付）

## 任務背景與目標

體驗強化循環。已收：UI 改版波、編年史波、輪迴波 1（碎片技能樹）。待做：輪迴波 2（傳承合成 + 殘頁線索）→ P4 擴規模。

## 已完成

- **dev HEAD `4b6d536`**（領先 origin/dev 12 commits，**推前問 Mike**；origin/dev = 62af0e5）：輪迴波 1 整包——ADR 0009 碎片經濟（三系掉落/12 節點成本表/memory_points 舊檔遷移含畸形檔守衛/buy 原子性 + missing_for）、樹狀圖像化輪迴畫面（三欄 + Line2D 前置連線 + 三態視覺 + 碎片餘額列）、15 張墨線圖示（兩輪退件後全數過目）。全套 840 PASS。三個 wt 工人驗收皆含大腦補充變異；review chain 依 Mike 指示跳過、驗收端加厚。
- **demo v3 已交付**：build/mac/sanity-toll.zip（225MB，2026-08-07 20:28，codesign 過；含事件卡改版 + 擴寫文案 + 編年史手記 + 碎片技能樹輪迴畫面）。
- worktree/分支全清，無 agent 在跑。UI 改版波 + 編年史波已推 remote（62af0e5）。

## 收斂時進行中的工人

無。

## 決策

- 已解：ADR 0007/0008/0009 全落地；memory_points 降 OPTIONAL（econ 工人申報、大腦裁定）；三個死 key 移除。
- 尚未明朗：波 2 配方效果數值（brief 前定）；選項按鈕寬度（Mike 看 demo）。

## 下一步（依序）

1. **Mike 玩 demo v3**：驗編年史手記 + 碎片技能樹 + 事件卡（含按鈕寬度取捨）。回饋可能觸發調整輪。
2. **輪迴波 2**（feature/heirloom-synthesis）：傳承物合成（三配方：蒼白面具+螺旋印記→深海的臉／墓穴寒霜+蒼白面具→不沉的骨／墓穴寒霜+螺旋印記→潮汐的錨；效果數值 brief 定）＋隱藏配方線索（編年史章末「殘頁」段 ×3 + 洞見選項意象 ×3，配對表 brief 定稿）＋合成檯 UI（傳承庫改造）。合成產物需 imgen 圖示 ×3（追加 ~$0.2）。
3. 波 2 完 → P4 擴 A 規模（3 線/60~80 事件/6~8 結局 + 平衡，含碎片經濟調參）。

## 流程備忘（給接手的大腦）

- git 一律 `git -C`；gate 不鏈複合指令；主 checkout 收新內容先 --import（memory: brain-ops-discipline）。
- TaskList 看不到 mailbox 工人；主 checkout 落檔用 Bash heredoc；派工帶「SendMessage 回 main（帶 summary），idle 不算回報」；工人 idle 無報告先查 worktree 落地再敲。
- 產圖任務：畫面無文字/底色一致要寫進 brief 驗收，大腦全數過目不抽查（rejection-log 有記錄）。
- demo 打包：apply mac-demo-preset.patch → export-pack → 中立目錄 export_smoke → export-release → apply -R。
- .translation 合併衝突=CSV 重生再 add；六列 chronicle zh 卡 120 上限。
- 低優先 backlog：main_menu_gate_tests fixture_broken 舊 int cost；en key rack/board 分家；item.name 註冊自動推導；N3 段落 event_id 語意（軌跡拼裝波）；art helper 三處複製；event_db.gd:42 死引用；M2/N6/N4/N7/N8；imgen 三洞。

## 時程

Mike 驗 demo v3 → 輪迴波 2 → P4（1~2 週）→ Coming Soon ≥2 週 → 發售目標 10 月初。
