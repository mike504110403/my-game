# Brief: Wave 4a 修正輪 — review 打回項（feature/content-fill 續作）

## 目標
修平衡死牌 5 張、敵人離群值 1 隻（大腦已開例外）、測試假防護 2 處、翻譯 7 條。在 `feature/content-fill`（HEAD d9e0593）加 commit，不 rebase。

## 範圍
可動：`data/cards.json`（僅本 brief 指定的 5 張新卡 + creeping_dread 的 desc 文案）、`data/enemies.json`（僅 shoggoth_spawn，大腦例外授權）、`translations/strings.csv`（指定翻譯修正；改後重跑 `godot --headless --path . --import` 並一起 commit）、`tests/content_fill_tests.gd`（含補 `.uid`）、`tests/run_state_tests.gd`（若 seed 因平衡調整失效需重搜）。
不碰：其他一切（含 card_db.gd、run_state.gd、battle_state.gd、scenes、relics）。

## 修正項（照此實作；規則互斥或與現實不符 → 停下用 SendMessage 回 main 回報——上一輪工人違反此條沒回報 S3 衝突，這次不要再犯）

### 平衡（數值照抄，不要自行再調）
1. `chorus_of_screams`：維持 2費/8傷 all_enemies，effects 追加 `{"op":"apply_status","value":1,"target":"enemy","status":"vulnerable"}`；en/zh_TW desc 同步（傷害+易傷）。
2. `blood_offering`：cost 0、damage 5、san_cost 1；desc 同步。
3. `ward_of_ash`：cost 0、block 4；desc 同步。
4. `clarity_of_purpose`：2費、effects 改 draw 2 + block 5（self）；desc 同步。
5. `pact_of_whispers`：cost 0、draw 2、san_cost 1；desc 同步。
6. `shoggoth_spawn`（例外授權）：max_hp 70→55、intent damage 14→12（san_damage 2 不動）。
7. `black_covenant` 不動（大腦裁定維持）。

### 測試守護
8. 「全敵可戰」三條 `>= 0` 斷言（content_fill_tests.gd:119-121）是假防護（斷言的是 BattleState 自身 clamp）——改為：每隻敵 3 回合後 `player_hp() < player_max_hp()`（9 隻 pattern 前 3 步皆含 damage，成立）；對 shoggoth_spawn/brine_witch/whisper_swarm/abyssal_high_priest 另斷言 `player_san() < 50`。變異驗收：把任一隻敵的 intent value 全改 0（臨時資料變異）→ 該敵斷言紅。
9. 「全卡可打」補斷言：play_card 回傳 events 不含任何 `ignored` 鍵。
10. starter_count 呼叫點守護：查 card_db.gd 是否有包含該呼叫（:349 附近）的上一層私有 per-card 驗證函式；有 → 白箱餵壞 starter_count 走該層，斷言錯誤清單非空（變異驗收：刪呼叫點該測試紅）；沒有 → 在 helper 測試旁註明「呼叫點接線無自動守護，seam 注入排 backlog」並回報，不硬造。
11. 補 `tests/content_fill_tests.gd.uid` 進 commit。

### 翻譯修正（僅 zh_TW 欄，key 與 en 不動，除非註明）
12. `card.blood_offering.name`：獻血儀式 → 血之獻祭。
13. `enemy.barnacled_horror.name`：附貝恐懼 → 藤壺駭物。
14. `enemy.brine_witch.name`：鹽水巫女 → 鹹潮女巫。
15. `enemy.ghast.name`：食屍鬼 → 魘魔。
16. `card.mind_over_matter.name`：心志凌駕 → 意志凌駕血肉。
17. `card.whispering_madness.name`：囈語瘋狂 → 狂亂囈語。
18. `card.parting_blow.name`：訣別一擊 → 抽身一擊。
19. `card.creeping_dread.desc`（既有卡文案例外授權，效果不動）：en 改 "Apply Vulnerable to yourself."、zh_TW 改 「對自己施加易傷。」

### 平衡探針（一次性，非測試）
20. 用整合測試現成策略寫一支臨時腳本（放 scratchpad，不 commit）跑 100 個 seed 的完整 run，回報勝率與平均陣亡場次。只回報數字，不做進一步調整。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出；desc/數值改動會讓文案一致性相關斷言與 seed 需要跟上）。
2. `--quit-after 2` 無 script error。
3. 變異紅→綠實跑（附紅綠輸出）：(i) 修正項 8 的 intent 歸零變異；(ii) 修正項 10 的呼叫點刪除變異（若走白箱路線）；(iii) 平衡改動後若重搜 seed，重驗「SAN 規則 2 p 釘 0 → 紅」仍成立。
4. 嚴格支配重掃：用 reviewer 的標準（同 type、cost≤、san≤、全效果維度≥且一項>）程式化重掃 32 張，回報「零支配對」或列出殘餘（含涉及既有卡的，僅回報不修）。
5. 修正項逐條對照 + 探針數字。

## 紀律
/tdd。變異驗證後 `git diff` 確認生產碼/資料乾淨還原。

## 禁止事項
不動修正項未列的卡/敵；不改 en 文案（除 19）；不改 key 名；不 rebase/squash；不 push；不動 dev/main；不碰 `.claude/wip.md`。

## 回報格式
done 時必附：1. commit hash + `git diff --stat d9e0593..HEAD`；2. 變異紅→綠輸出 + 全套綠輸出 + 支配重掃結果 + 探針勝率；3. 修正項 1–20 逐條對照。
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合。
