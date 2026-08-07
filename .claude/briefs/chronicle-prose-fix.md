# Brief: chronicle-prose-fix — S1 修正輪（高相似段改寫為回憶體）

## 目標

review 抓到 27 段中 21 段是對應 ev_*.text 的人稱時態改寫（en 相似度 0.49~0.84、最長連續 30 詞逐字同）。編年史是完線獎勵內容，玩家不該重讀剛在事件卡上看過的句子。修正：**高相似段全部改寫成「回憶」——同一事實、全新句子**，用手記者的事後視角（知道結局的人回望、選擇性記憶、情緒沉澱）而非現場重述。低相似的 6 段原創段（ch_05.p2/p3、ch_06.p1/p2/p3、ch_07.p4）是正確範本，照那個水準寫。

- **修正對象（可執行判準）**：對每段跑 word-level SequenceMatcher（en，autojunk=False）對照其 event_id 對應的 ev_*.text／ending_*.text——凡 ratio ≥ 0.5 或最長連續逐字 run ≥ 12 詞者必改，改到 ratio < 0.4 且 run < 8；zh 用字元級同標準（ratio < 0.45）。reviewer 點名的 ch_02.p1/p2、ch_03.p2/p4、ch_04.p1/p3、ch_07.p2 必在名單內，其餘以量測為準。
- **不變的**：事實約束（劇本 + 擴寫版事件文與結局文，不新增事實）；第一人稱過去式（ch_07.p4 的現在式收筆是裁定保留的例外，不動）；每段 zh 60~120 字、en ≥150 字元；paragraphs 的 event_id 綁定與章節結構完全不動；title 不動。
- 可保留單一的**招牌意象詞**（如「不隨浪的節奏」等已是角色記憶錨點的短語）但不得整句照搬。

## 範圍

translations/strings.csv（僅 chronicle.* 段落列）、translations/*.translation（--import 同 commit）。data/chapters.json 不動。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-chronicle-prose（沿用，HEAD 應為 1ba21c9——開工先確認）
- 分支：wt/chronicle/prose；git 一律 `git -C` 顯式路徑；不 merge、不 push、不切分支
- 快取已建；Godot 4.7 CLI：godot

## Seam（測試邊界）

內容任務，守門=既有測試（含 chronicle_scene_tests 的自讀 JSON 比對）。不動 tests/。

## 驗收標準（可執行）

1. 相似度稽核腳本實跑（附輸出）：27 段全列 ratio 與 max run，全部低於門檻；改寫前後對照名單。
2. 長度稽核：全段仍合規（附輸出）。
3. 全套測試 ALL TESTS PASSED。
4. key 集合零變動（只改內容欄）。
5. commit。

## 紀律

- 逐段先讀對應事件文與劇本段再改寫；寧可換角度（事後才懂的細節、當時沒說出口的感受、對比「現在知道的」）也不要同義詞替換。
- 規則互斥停下 SendMessage 回報 main。

## 禁止事項

- 不動 ev_*/ending_*/ui.*/item.*/chronicle.*.title 列、chapters.json、tests/、src/、scenes/、docs/
- 不 push；不用 git add .、不用 --force 類參數

## 回報格式

done 時必附：1. commit + diff --stat（基準 1ba21c9）；2. 相似度/長度稽核實跑輸出；3. 驗收逐條；4. 逐段改寫摘要（段 key｜改寫角度一句話）；5. 張力/偏離（無則明寫「無」）；6. SendMessage 送 main（帶 summary），idle 不算回報。
