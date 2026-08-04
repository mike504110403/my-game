# Brief: Wave 1 修正 — imgen 管線退件重做（feature/imgen-pipeline）

## 目標
修復 security review（NEEDS-FIX：manifest 路徑信任邊界）與 code review（NEEDS-FIX：參考圖路徑解析 + 串接零覆蓋）指出的問題。核心觀念：**manifest 是不受信輸入**，其中所有路徑都要通過解析與範圍檢查。

## 範圍
同原 brief：`tools/imgen/**`。其他不碰。

## 必修（major/medium，缺一不收）

1. **路徑 containment（generate.py `resolve_out_path`）**：`out` 一律相對 manifest 目錄解析，resolve 後必須位於 manifest 目錄之下，否則 raise ManifestError；絕對路徑一律拒絕。`validate_manifest` 階段就擋（含 `..`、以 `/` 開頭），讓 `--dry-run` 能提早發現。
2. **`reference_image` 同套規則**：抽共用 `resolve_input_path(raw, manifest_dir)`，相對 manifest 目錄解析 + containment（修掉現在相對 CWD 的 bug，code review 實測從別目錄跑會 FileNotFoundError）；讀取前驗 magic bytes 確為 PNG/JPEG（不只看副檔名）+ 大小上限，非圖片拒絕。
3. **串接測試補洞（test_generate.py MainGenerateTests）**：manifest 帶真實 `style_suffix` + 存在的 `reference_image`，對 mock 的 `call_args` 斷言：prompt 結尾是後綴、參考圖參數是解析後路徑。**變異必紅**：拿掉 style_suffix 串接或硬傳 reference=None，此測試必須紅。
4. **修假防護 `test_api_key_never_printed`**：不 mock `call_gemini_api`（key 唯一流經處），改 mock `urlopen` 拋帶 key header 的真實 HTTPError，走完整錯誤處理路徑後斷言 stdout/stderr 不含 key。**變異必紅**：把錯誤處理改成 `print(e.hdrs)` 之類洩漏寫法，此測試必須紅。

## 應修（low/minor，順手做完）

5. `base64.b64decode(..., validate=True)`；寫檔前驗 PNG magic bytes（`\x89PNG\r\n\x1a\n`）；size cap 20MB；temp file + `os.replace` 原子寫入。
6. 裝拒絕 redirect 的 opener（key header 不跟隨 redirect 離開原 host）。
7. `--dry-run` 檢查 reference_image 存在；dry-run 測試斷言改整行片段（`[a] -> `、實際 out 路徑、實際 prompt 內容），消除恆真斷言。
8. `read_api_key()` 只呼叫一次。
9. 測試統一在 setUp 接管 stdout/stderr，消除執行雜訊。
10. `validate_manifest` 回傳語意二選一（純函式或明文 in-place）；補 jpeg 分支與 `inline_data`（snake_case）fixture 各一條測試。

## Seam
不變（CLI + unittest）。manifest 格式不變，但語意收緊：路徑越界從「接受」變「validate 即拒絕」。

## 驗收標準（可執行）
1. `python3 -m unittest discover tools/imgen` 全綠（附輸出）。
2. 變異必紅三連（各附紅輸出 + 還原綠輸出）：(a) `out: "../../x.png"` 的 manifest → `--dry-run` 非 0 且訊息指出越界；(b) 拿掉 style_suffix 串接 → 串接測試紅；(c) 錯誤處理改印 headers → key 測試紅。
3. `--dry-run` 對 manifest.example.json 正常 exit 0。
4. **本次禁止任何真實 API 呼叫**（行為變更全部用 mock 驗證，smoke test 上輪已做過）。

## 禁止事項
同原 brief；另：不改 CLI 介面、不改 manifest 對外格式（只收緊驗證）、真實 API 呼叫 0 次。

## 回報格式
1. commit hash + `git diff --stat`（相對上一個 commit d9e04e8）
2. 測試實際輸出（含三組變異紅→綠）
3. 必修 4 條 + 應修 6 條逐條對照
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合——只結束回合我收不到內容。
