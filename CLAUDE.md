# Sanity Toll（理智的代價）

克蘇魯風單人卡牌 roguelike，目標：走完 Steam 上架全流程，小而完整。

## 遊戲定義

- **骨架**：run 制牌組構築（Slay the Spire 型）。一場 run 15–20 分鐘、1 角色、30–40 張卡、8–10 種敵人、1 Boss。死了重來，成長只在 run 內（牌組 + 遺物 + SAN 狀態）。
- **SAN 機制（極簡三規則）**：
  1. 強力卡標「褻瀆」（`san_cost > 0`），打出扣 SAN。
  2. SAN 越低，戰鬥獎勵抽卡混入「瘋狂卡」（負面卡）機率越高。
  3. SAN 歸零不死，進入「發狂」：每回合開始隨機棄 1 張手牌。
- **美術**：單色墨線版畫風（dark ink etching）。深色羊皮紙底 + 墨黑 + 單一血紅強調色。全部 AI 生成，Steam 上架勾 AI disclosure。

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
