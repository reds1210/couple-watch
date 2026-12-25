# 畫面設計的原始檔

這裡的程式會產生設計畫布上的每一個畫面，包含可以操作的原型。畫布本身在專案主人的 Claude 帳號裡，名稱是「手錶畫面風格」，只有主人看得到。

目前的畫面**還沒定案**，見 `docs/design.md` 開頭。

## 指令

需要 Node 22 以上。只有截圖與點擊測試需要 Microsoft Edge，裝在別的位置時用環境變數 `EDGE` 指定。

```bash
node tools/design/build.mjs              # 從零產生全部畫面到 out/（不進版本控制）
node tools/design/test/all.mjs           # 用真的滑鼠與觸控事件點過原型和手機流程，約 1 分鐘
node tools/design/shot.mjs 名稱 W11-partner-42 P2-today-mini   # 幾個畫面並排截成 out/preview/名稱.png
node tools/design/refs.mjs               # 所有畫面的參考圖
python tools/design/crop.py tools/design/out docs/design       # 切成 docs/design/*.png，需要 Pillow
```

直接用瀏覽器打開 `out/preview/X1-two-watches.html` 就能操作原型，需要網路（字體與 React 從 CDN 載入）。

## 檔案

| 檔案 | 內容 |
|---|---|
| `lib.mjs` | 手錶外殼、輸出檔案的格式 |
| `dial.mjs` | 錶盤風格的顏色、字體、刻度、指針、圓環 |
| `screens.mjs`、`proto.logic.js`、`proto.mjs` | 原型 `X1`：畫面、行為、組合 |
| `states.mjs` | 從原型取出某一個狀態，變成靜態畫面 |
| `full-watch.mjs`、`full-phone.mjs`、`flow.mjs`、`gaps.mjs` | 其他手錶與手機畫面；`flow.mjs` 是第一次設定 |
| `look-a.mjs`、`look-b.mjs`、`look-c.mjs` | 一開始給主人選的三種風格，選中的是 C |
| `index.mjs`、`canvas.json` | 畫布的分頁與排列；`canvas.json` 是交接當時的索引 |
| `mini-dc.js`、`mount.mjs`、`cdp.mjs` | 本機測試用：代替畫布的執行環境、操作瀏覽器 |

## 更新畫布

1. 先從畫布讀回目前的 `project/canvas.json` 和要改的檔案。主人可能直接在畫布上改過，那些修改要保留。
2. 改這裡的程式，執行 `build.mjs`，看過截圖。
3. 只上傳有改的檔案，並帶上剛才讀到的版本號。

`out/project` 與畫布在 2026-12-26 逐檔比對過，77 個畫面和索引完全相同。
