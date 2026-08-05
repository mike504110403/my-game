# Sanity Toll（理智的代價）

克蘇魯風單人敘事遭遇卡遊戲（2026-08-05 轉向，見 ADR 0006），目標：走完 Steam 上架全流程，小而完整。

## 遊戲定義

- **骨架**：遭遇事件為主體的敘事 roguelite。每個遭遇 = 一張大幅精美事件卡（插圖 + 敘事文字）+ 2~3 個選項；每個選項有效益與代價（動 HP／SAN／道具／旗標）；旗標驅動的事件鏈串成多故事線與多結局。一輪 run 15~20 分鐘走 12~15 個事件節點。**沒有卡牌戰鬥系統。**
- **資源**：HP 歸零 → 死亡結局。**SAN 是雙面刃**：強力選項的代價扣 SAN；低 SAN 鎖住部分理性選項、開啟「瘋狂洞見」選項；SAN 歸零不死，進入發狂結局線。道具 = 帶效益的故事旗標。**強制轉場優先於選項宣告的結局**（Mike 裁定 2026-08-05：最後一步 SAN 歸零照樣被拉進發狂線、好結局作廢——刻意的殘酷，P3 內容可拿來設計「賭最後一手」的選項）。
- **局外成長（輪迴）**：每輪結束依走的深度與結局結算「殘存記憶」點數 → 記憶技能樹（10~15 節點：上限、開局道具槽、預視等）；完成特定故事線掉「傳承戰利品」進傳承庫（開局可裝 1~2 件，庫即成就頁）。
- **規模（C 先行）**：先做 1 條線 + 3 結局（約 25 事件卡）驗手感；驗證過才擴到 3 線／60~80 事件／6~8 結局（含死亡、發狂兩個通用結局）。
- **文案**：大腦雙語同步產出（en + zh_TW 走翻譯 CSV）；Mike 只審 zh_TW 的線骨架 + 抽查 5 張。
- **美術**：單色墨線版畫風（dark ink etching）。深色羊皮紙底 + 墨黑 + 單一血紅強調色。全部 AI 生成，Steam 上架勾 AI disclosure。名稱與主視覺（keyart b）沿用。

## 技術約定

- **引擎**：Godot 4.7（brew cask 安裝，CLI 直接用 `godot`，即 `/opt/homebrew/bin/godot`）。
- **資料驅動**：卡牌/敵人數據一律 JSON（`data/`），不寫死在場景或腳本。
- **i18n**：第一天起所有玩家可見字串走翻譯表（`translations/strings.csv`，en + zh_TW），程式裡只用 key，不寫死字串。
- **測試**：headless 跑 `godot --headless --path . -s res://tests/run_tests.gd`，輸出 `ALL TESTS PASSED` 為綠。
- **生圖管線**：`tools/imgen/` 腳本呼叫 Gemini API（`gemini-2.5-flash-image`），key 讀 `~/.config/gemini/api-key`，**key 不進 repo、不進 log**。

## 發佈約定

- **平台**：Steam，Windows + Linux build（衝 Steam Deck 相容）。macOS 不出（免 Apple 帳號/公證）。
- **定價**：$2.99 USD，首發 -10%。
- **本次不接 Steamworks SDK**（無成就/雲存檔），純 DRM-free build 上傳。
- 未來保留 web/app 後路：不用平台專屬 API，UI 解析度 1280x720 起跳可縮放。

## Git flow

- 功能從 `dev` 切 `feature/<名稱>`；驗收 + review 過後地端 `merge --no-ff` 回 `dev`。
- feature 分支不推 remote；`dev` 推 remote 前必問 Mike。

## 決策紀錄

ADR 在 `docs/adr/`（Matt 慣例：三條件全中才寫）。進行中工程狀態見 `.claude/wip.md`。
