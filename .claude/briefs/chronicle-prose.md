# Brief: chronicle-prose — 編年史章節正文（雙語）+ ev_dawn_ferry 條件中立修正

## 目標

把 engine 輪的 2 章佔位換成正式內容。**手記體**：第一人稱、過去式（輪迴者的回憶筆記），與遊戲內二人稱現在式刻意區隔；克制克蘇魯，事實嚴格對齊 docs/story/c-line-script.md 與 data/events.json 現行內容（含 strings.csv 擴寫版事件文），不新增劇情事實。

**章節結構（定案，7 章 = 4 進程章 + 3 終章變體；ADR 0007 寫 4~6 章，終章是短變體、實際體量相當，此偏離已由大腦裁定）**：

| id | 標題方向 | unlock | 段落綁定事件（paragraphs 的 event_id 池） |
|----|----------|--------|-------------------------------------------|
| ch_01 | 靠岸 | events_any [ev_dock] | ev_dock/ev_streets/ev_inn/ev_room7（3~5 段） |
| ch_02 | 鹽、石與空鐘樓 | events_any [ev_church, ev_graveyard, ev_crypt, ev_followed] | 同左（3~5 段） |
| ch_03 | 潮線之下 | events_any [ev_tidal_stairs, ev_wreck, ev_watcher, ev_witch] | 同左（3~5 段） |
| ch_04 | 大潮之夜 | events_any [ev_procession, ev_mob, ev_shore_night, ev_sea_cave, ev_rite] | 同左（3~6 段） |
| ch_05 | 黎明渡輪 | ending ending_calm | ev_dawn_ferry + 回望（2~4 段） |
| ch_06 | 退潮交還 | ending ending_death | 泛用死亡回顧，不綁定特定死法（2~3 段，event_id 用實際存在的事件） |
| ch_07 | 霧的另一側 | ending ending_madness | ev_madness_onset/ev_mad_streets/ev_mad_priest/ev_mad_notices（3~4 段） |

- 每章 `art` 從 assets/art/events/ 現有 25 張挑一張最切題的（檔名去 .png）；ChapterDB 驗證會擋不存在的檔。
- 段落長度：zh 每段 60~120 字、en 同資訊量道地重寫；title 短（≤8 字 / ≤4 words）。
- **手記敘事者身分**：不點名、不給名字，只保留「我回來過很多次」的輪迴暗示（呼應局外成長）；終章各自以該結局的「我」收筆。
- **不寫**任何合成配方/殘頁線索（輪迴波未定案，之後另補）；不引用玩家沒見過機制名詞（SAN/HP 等 UI 詞彙禁入正文）。

**附帶修正（Mike 裁定 2026-08-06）**：`ev_dawn_ferry.text` 主文「她跟在你身後半步」改條件中立——不得斷言妹妹在場，寫法要讓「帶著她離開」與「只帶著日記離開」兩種玩家都讀得通（暗示、留白皆可）；zh+en 同步，並把 docs/story/c-line-script.md 該事件的 zh/en 主文同步成新版（劇本是事實源，必須一致）。

## 範圍

data/chapters.json（重寫為 7 章）、translations/strings.csv（chronicle.ch_* 全數重建：7 title + 全部段落 key；替換掉佔位列；**ev_dawn_ferry.text 一列**；其他列不動）、translations/*.translation（--import 重生同 commit）、docs/story/c-line-script.md（僅 ev_dawn_ferry 主文段）。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-chronicle-prose（HEAD 應為 ed07fa1，開工先確認）
- 分支：wt/chronicle/prose；git 一律 `git -C` 顯式路徑；不 merge、不 push、不切分支
- **開工第一步 `godot --headless --path . --import`**；Godot 4.7 CLI：godot

## Seam（測試邊界）

內容任務。守門的是既有機制：ChapterDB 四路啟動閘門 + chapter_db_tests 對真實資料的驗證（key 存在、art 存在、event/ending id 真實、章數 >= 2）。不新增測試。

## 驗收標準（可執行）

1. 全套 `godot --headless --path . -s res://tests/run_tests.gd` → ALL TESTS PASSED（佔位 key 移除後若有測試引用佔位 key 而紅，修測試 fixture 不修產品碼，並在回報說明）。
2. CSV 稽核（python3 實跑附輸出）：key 集合 diff 清單=預期（舊佔位刪、新章 key 增、ev_dawn_ferry.text 改、其餘不動）；欄數/CRLF 完整。
3. 長度稽核（實跑附輸出）：每段 zh 60~120、en ≥150 字元；title 長度合規。
4. grep 佐證：chapters.json 無 "PLACEHOLDER"；strings.csv 無「佔位」殘留；ev_dawn_ferry.text 新版不含「她跟在」及任何斷言妹妹在場的句子（zh/en 都查）。
5. 對照表：逐章列出 unlock、art、各段 event_id 與「取材自劇本哪一段」；ev_dawn_ferry 新舊句對照。
6. commit（.json/.csv/.translation/劇本同 commit 或分二 commit 皆可，訊息說明）。

## 紀律

- 事實拿不準寧可留白；逐段先對劇本與擴寫版事件文再動筆。
- zh 先寫、en 道地重寫非機翻；手記體全篇時態人稱一致。
- 規則互斥（含 brief 前提與現況不符）停下 SendMessage 回報 main，不自行取捨。

## 禁止事項

- 不動 src/、scenes/、tests/（驗收 1 的 fixture 例外，要申報）、data/events.json、data/endings.json、ev_*（dawn_ferry.text 除外）/ui.*/item.* CSV 列
- 不 push；不用 git add .、不用 --force 類參數

## 回報格式

done 時必附：1. commit hash + diff --stat（基準 ed07fa1）；2. 稽核/測試實際輸出；3. 驗收逐條對照；4. 逐章對照表 + dawn_ferry 新舊句；5. 張力/偏離與順路發現（無則明寫「無」）；6. SendMessage 送 main（帶 summary），idle 不算回報，未獲回應重送並標明。
