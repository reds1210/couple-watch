# Couple（開發代號）

以 Apple Watch 為主角的雙人互動 App：觸碰、心跳、心情、健康狀態與位置，從一個人的手腕傳到另一個人的手腕。開發中，正式名稱未定。

**接手的人請先讀 [`docs/handover.md`](docs/handover.md)**：現在到哪裡、先做什麼、怎麼跑。

- `Apps/`、`Extensions/`：iPhone 與 Apple Watch 的 SwiftUI 程式
- `Packages/CoupleCore`：純邏輯（加解密、事件、節奏、同步），在 Linux 上測試
- `Packages/CoupleKit`：HealthKit、定位、WatchConnectivity、網路
- `server/`：Cloudflare Workers 後端，只轉送密文
- `tools/fake-partner`：在電腦上扮演另一半的測試程式
- `docs/features.md`：第一版功能與感應器資料
- `docs/protocol.md`：通訊協定，所有程式以它為準
- `docs/core-guide.md`：App 使用核心邏輯時要遵守的規則
- `docs/design.md`、`docs/design/`、`tools/design/`：畫面設計的草案、圖片與產生工具（尚未定案）
- `docs/testflight-setup.md`：不用 Mac 的簽章與 TestFlight 設定

內容經端對端加密，伺服器看不到觸碰、健康數字或位置。

程式碼公開供閱讀，但沒有授權他人使用、修改或散布；保留所有權利。
