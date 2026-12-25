# 專案規則

**先讀 `docs/handover.md`**：目前進度、主人決定的事、還沒有答案的問題。狀況改變時要一起更新它。

**這個 repo 是公開的。** 任何人都看得到每一次 commit。
- 不放金鑰、憑證、token、Team ID、測試人員 email。金鑰只放 GitHub Secrets 與 Cloudflare Secrets。
- 不寫真實姓名、暱稱、地點、裝置序號，也不放真實健康資料。測試只用假資料。
- 不複製沒有授權或 GPL 的程式碼。

**`docs/protocol.md` 是唯一依據。** 要改格式或行為，先改文件，再改伺服器與 Swift，並更新 `docs/test-vectors/`。

## 平台限制（違反就會在真機壞掉）
- 手錶只能用 `URLSession` 的 HTTPS。WebSocket 與 Network.framework 在模擬器會通、真機不會通。
- 讀心率時不能震動：`WKInterfaceDevice.play` 會讓 HealthKit 暫停量測。
- 震動間隔至少 100 毫秒，而且 App 要在前景或有運動工作階段。
- 健康資料不得進 iCloud 或 CloudKit。金鑰可以放 iCloud 鑰匙圈。
- 活動圓環不可改色，也不可把兩個人的資料畫在同一組圓環。
- 螢幕常亮變暗時要遮住健康數字（`privacySensitive`）。
- 每個健康數字都要顯示量測時間。沒有新心率超過 15 秒就要顯示中斷。
- HealthKit 不會告訴你使用者拒絕了讀取，只會看起來沒有資料。

## 慣例
- 最低系統 iOS 27.0、watchOS 27.0；Swift 6 語言模式；SwiftUI；不用第三方 UI 套件。
- 程式碼與註解用英文，介面文字與文件用繁體中文（台灣用語）。
- 介面文字放 String Catalog，不寫死在程式裡。
- 純邏輯放 `CoupleCore`，不能 import 任何 Apple 專用框架（CryptoKit 用 `#if canImport(CryptoKit)`，否則用 swift-crypto）。

## 指令
- 伺服器測試：`cd server && npm test`
- 核心邏輯：推上 GitHub 後由 `core.yml` 在 Linux 執行 `swift test`
- 編譯與截圖：`gh workflow run app.yml`，再用 `gh run watch`、`gh run download`
- 這台電腦沒有 Mac 也沒有 Swift，Apple 相關程式一律靠雲端編譯驗證
