# WIP — Sanity Toll
更新：2026-08-07 收斂點 #8（編年史波全收合入 dev；輪迴波 1 開工中）

## 任務背景與目標

體驗強化循環。已收：UI 改版波、編年史波（ADR 0007）。進行中：輪迴合成制波 1（碎片技能樹，ADR 0008/0009）。

## 已完成

- **dev HEAD `18dc1fa`**（領先 origin/dev 74 commits，**推前問 Mike**）：編年史整包——ChapterDB 四路閘門、visited_events/achieved_endings 解鎖追蹤（舊檔相容）、手記閱讀場景 + meta 入口、7 章回憶體手記正文（S1 改寫輪 + 複審修正 + 複驗 PASS）、ev_dawn_ferry 條件中立（CSV+劇本）、ADR 0007/0008/0009。全套 765 PASS（**主 checkout 跑套件前必先 --import，否則假陰性**）。
- demo v2 已交付（build/mac/sanity-toll.zip，Mike 手感回饋未回）。

## 收斂時進行中的工人

（開工中，見下一步）

## 決策

- 已解：ADR 0009 碎片經濟五項全定（掉落公式/成本組合/遷移/三配方/線索埋點，Mike「照進」）；S1 回憶體裁定、現在式反思句認可、「那份紀錄我後來讀過」認領。
- 尚未明朗：波 2 配方效果數值；選項按鈕寬度（Mike 看 demo 再定）。

## 下一步（依序）

1. **輪迴波 1**（feature/meta-synthesis）：先派 econ 工人（skill_tree.json cost 改碎片組合、結算掉落、SaveStore fragments 遷移——sonnet，reviewer 用 opus）+ icons 工人（imgen 墨線風 12 節點 + 3 碎片圖示——haiku）平行；econ 合回 feature 後再派 tree-UI 工人（樹狀圖像化 meta 場景——sonnet，靠 econ 定的 API）。brief 要點見 ADR 0009。
2. 波 1 全收 → 打 demo v3（含編年史 + 新輪迴畫面）給 Mike。
3. 波 2 傳承合成 + 殘頁線索（配方 × 殘頁 × 洞見選項對應表在該波 brief 定稿）。

## 流程備忘（給接手的大腦）

- git 一律 `git -C`；**gate 步驟不鏈複合指令**（測試紅了 && 擋不住，exit 0）；主 checkout 收新內容先 --import。
- TaskList 看不到 mailbox 工人（TaskStop 用名字）；主 checkout 落檔用 Bash heredoc；派子代理帶「SendMessage 回 main（帶 summary），idle 不算回報」。
- .translation 二進位合併必衝突：合併後 CSV 重生再 add。
- demo 打包：apply mac-demo-preset.patch → export-pack → 中立目錄 export_smoke → export-release → apply -R。
- 六列 chronicle zh 卡 120 上限（ch_03.p4/ch_05.p3/ch_06.p2/ch_07.p1-p3），增補須同列等量削減。
- 低優先 backlog：en key rack/board 分家（可選）；item.name 註冊自動推導（whisper_shard）；N3 段落 event_id 語意鬆散（軌跡拼裝波重審）；art helper 三處複製；event_db.gd:42 死引用；M2/N6/N4/N7/N8；imgen 三洞。

## 時程

輪迴波 1 → demo v3 → 波 2 → P4 擴規模平衡 → Coming Soon ≥2 週 → 發售目標 10 月初。
