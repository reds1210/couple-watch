# 交接文件

最後更新：2026-12-26。寫給下一位接手的人或 AI。

這個 repo 是公開的，所以帳號、畫布連結和個人資料都不在這裡，需要時問專案主人。**動手前先讀 `CLAUDE.md`**，那裡是不能違反的規則。

## 1. 現在到哪裡

要做的是以 Apple Watch 為主角的情侶 App：觸碰、心跳、心情、健康狀態和位置，從一個人的手腕傳到另一個人的手腕。目標裝置是 Apple Watch Series 12（42mm、46mm）、iPhone 18 Pro Max 和 iPhone 13 mini。

目前在第 0 階段「打通管線」。後端和核心邏輯寫好了，App 只有骨架。兩件事最重要：

- **畫面設計主人還不滿意**，而且要求先不要動。沒有說是哪裡不滿意。
- **還沒有任何東西在真的手錶或手機上跑過**，伺服器也沒有部署過。

| 部分 | 狀態 | 位置 |
|---|---|---|
| 通訊協定 | 定案，所有程式照它寫 | `docs/protocol.md` |
| 伺服器 | 寫完，183 個測試通過；沒有部署過 | `server/` |
| 假的另一半（測試工具） | 可以用；對本機伺服器的 22 項端對端檢查全部通過 | `tools/fake-partner/` |
| 核心邏輯 | 寫完，331 個測試在 Linux 上通過；還沒用 Apple 的編譯器編譯過 | `Packages/CoupleCore/` |
| App 骨架 | 合併核心邏輯之前能編譯、能在模擬器執行；**合併之後還沒編譯成功過**，因為雲端排不到機器。畫面是佔位用的 | `Apps/`、`Extensions/`、`Packages/CoupleKit/` |
| 真機探針 | 寫完，沒在真機跑過 | 兩個 App 首頁的「真機探針」 |
| 簽章與 TestFlight | 腳本寫完，只用假憑證演練過 | `docs/testflight-setup.md` |
| 畫面設計 | 草案，未定案 | `docs/design.md`、`docs/design/`、`tools/design/` |
| 介面元件 | 只有基礎，照目前的草案做；留在分支 `ui`，沒有合併 | 分支 `ui` 的 `Packages/CoupleUI/` |

## 2. 先做什麼

1. **問主人畫面哪裡不滿意**：風格、版面、操作方式，還是整個方向？`docs/design.md` 第 9 節還有三個問過、沒得到答案的問題。得到答案之前不要改畫面，也不要寫正式的 SwiftUI 畫面。
2. **確認 App 合併後能編譯**：`gh run list --workflow app.yml --branch main`。綠燈就沒事；顯示取消就用 `gh run rerun <編號> --failed` 重排；紅燈多半是核心邏輯第一次遇到 Apple 的編譯器，看紀錄修正。
3. **不必等設計就能做的事**，大多卡在主人的帳號（見第 5 節）：
   - 部署伺服器，確認它連得到 Apple 的推播。
   - 照 `docs/testflight-setup.md` 簽章，把 App 裝到真機。
   - **在兩支手錶上跑真機探針。** 結果會決定後面怎麼做，不要跳過（見第 8 節）。
4. 設計定案後才進入第 1 階段。

## 3. 主人決定的事

這些是主人親自選的，要改先問。

| 項目 | 決定 |
|---|---|
| 對象 | 先兩個人自己用（TestFlight），之後上架 App Store |
| 情境 | 遠距離、同城、同住都要支援 |
| 第一版功能 | 四類全做：碰觸、傳心意、知道對方好不好、一起做的事 |
| 健康資料 | 直接顯示數字給對方看 |
| 位置 | 距離、到家通知、即時地圖；查看對方位置時**不提示**對方 |
| 經期 | 要做，並顯示日期 |
| 手錶優先 | 很多功能要在手錶上完成，尤其是感應器的各種資料 |
| 開發環境 | Windows，沒有 Mac；原始碼公開，換取免費的雲端編譯 |
| 畫面風格 | 從三種裡選了「C 錶盤」。這是在說「還不滿意」之前選的，要再確認 |
| 節奏 | 先設計 UI/UX，再寫畫面；喜歡用多個代理平行加速 |

**還沒決定**
- App 名稱：主人要獨立討論，還沒有想法。開發代號是 `Couple`。查過台灣 App Store，「同一刻」「腕上見」沒有同名的 App，可以當討論的起點。
- 識別碼（bundle identifier）：第一次上傳後**不能再改**。可以選一個和名稱無關的，這樣名字沒定也能先安裝。

## 4. 功能與階段

每個功能的內容、每個感應器傳什麼、費用與備案都在 **`docs/features.md`**，那是主人核准過的範圍。

| 階段 | 內容 | 完成標準 |
|---|---|---|
| 0 打通管線 | 骨架、雲端編譯、伺服器、設計稿、簽章、真機探針 | 兩支手機和兩支手錶都裝到 App；推播能讓手錶震動；探針數據齊全 |
| 1 想你 | 配對、加密、觸碰、回碰、送達、安靜時段、錶面小工具、在一起天數 | 連續 50 次觸碰全部送達；重開機、飛航模式後會補收 |
| 2 心跳 | 即時心跳、15 秒心跳片段、牽手 | 連續 5 分鐘不中斷，畫面延遲在 10 秒內 |
| 3 健康與位置 | 今日數字、異常提醒、地圖、距離、方向、到家、經期 | 數字與「健康」App 一致；關掉一項後對方立刻看不到新資料 |
| 4 心意 | 語音、塗鴉、心情 | 兩種錶面互傳不變形；離線錄的會補送 |
| 5 一起做 | 一起運動、同步呼吸、約會紀錄 | 一起走 30 分鐘，雙方資料完整 |
| 6 上架 | 隱私權政策、同意畫面、刪除全部資料、審核用示範模式、加密申報、英文版 | 送審通過 |

之後才考慮：心電圖做成卡片、手勢傳情、一起玩水、兩人靠近一起震動。

第 1 階段一定要先做的雜項：把 App 接上 `CoupleCore`；金鑰存 Keychain；`couple://` 網址與相機權限說明（配對用）；`urgent` 需要的時效性通知權限；早上合併通知的文字 `push.morning.title`、`push.morning.body`（次數用 `%@`），App 裡還沒有。

到了那個階段才要決定的技術細節：語音檔的封裝用 m4a 還是 ADTS（第 4 階段）；`liveStart` 推播權杖什麼時候用（伺服器會存，還沒有地方用到）；約會卡片 `card` 的格式（第 5 階段）。

## 5. 需要主人親自做的事

1. 加入 Apple Developer Program（個人，每年 US$99，台灣約 NT$3,390），姓名要用法定姓名。
2. 開 Cloudflare 免費帳號並登入（`npx wrangler login`）。
3. 決定識別碼。
4. 建立 GitHub 環境 `testflight` 和裡面的七個祕密。
5. 兩支手錶更新到 watchOS 27.3。順便看型號：A3582 或 A3587 是行動網路版，會影響手機不在身邊時的行為。
6. 把另一半加為 TestFlight 內部測試人員。
7. 向 Apple 申請位置推播權限，不保證通過。

不要替主人建立帳號、登入或輸入付款資料。

## 6. 怎麼跑

只需要 Node 24 和 GitHub CLI（`gh`，已登入）。這台電腦沒有 Mac、Swift、Docker 和 WSL，Apple 相關的程式一律靠雲端編譯。下面的指令以 Git Bash 為準。

```bash
# 伺服器
cd server && npm ci
npm test                       # 在 Workers 的執行環境裡測試
npm run typecheck
npm run dev                    # 本機伺服器 http://localhost:8787，邀請碼是 local-dev

# 假的另一半（另開一個終端機，先執行上面的 npm run dev）
cd tools/fake-partner && npm ci
node main.ts                   # 列出全部指令
node main.ts selftest          # 一次扮演兩個人跑完整流程
node main.ts vectors           # 用測試向量檢查加密

# App：雲端編譯與模擬器截圖
gh workflow run app.yml
gh run watch
gh run download <編號> -n screenshots

# 核心邏輯：推送後由 core.yml 在 Linux 執行 swift test

# 畫面設計
node tools/design/build.mjs    # 重建整個畫布與原型，說明在 tools/design/README.md
```

## 7. 各部分細節

### 伺服器 `server/`

Cloudflare Workers，每對情侶一個 Durable Object（內建 SQLite）。只存密文，讀不到內容。

- 測試涵蓋配對、補收、重複事件、權限、長輪詢、即時通道、推播順序、安靜時段、分享開關與刪除。
- **沒有試過**：真的 Cloudflare、真的 Apple 推播。推播是用假的 Apple 伺服器測的。
- 觸碰走哪條路由設定 `TOUCH_ROUTE` 決定，預設 `poll-then-phone-then-watch`。另有 `phone-only`、`watch-only`、`both`，給探針比較延遲用。
- 推播獨立在 `src/apns.ts`，只用標準的 `fetch` 和 WebCrypto，需要時可以搬到 Node（Apple 只接受 HTTP/2）。

第一次部署（主人登入之後）：

```bash
cd server && npm ci
npx wrangler login
npx wrangler deploy
npx wrangler secret put SIGNUP_CODE   # 建立配對要用的邀請碼，要長而且隨機
npx wrangler secret put ADMIN_CODE    # 只給下面的檢查用，同樣要長而且隨機
curl -X POST https://<網址>/admin/apns-check -H "Authorization: Bearer <ADMIN_CODE>"
```

- 最後一行回 `403 MissingProviderToken`，就代表 Cloudflare 連得到 Apple，這一步不需要 Apple 帳號。
- 接著讓假的另一半對部署好的伺服器跑一次：在 `tools/fake-partner` 執行 `COUPLE_SERVER=https://<網址> SIGNUP_CODE=<邀請碼> node main.ts selftest`。
- 網址裡的子網域是公開的，不要用真實姓名或信箱名稱。
- 有 Apple 帳號之後，再用同樣的方式放入 `APNS_KEY_P8`、`APNS_KEY_ID`、`APNS_TEAM_ID`、`APNS_BUNDLE_ID`。沒有它們時，推播會直接略過，其他功能照常。這把金鑰要同時能用在 sandbox 和 production。

要知道的限制：
- 免費方案每天大約只能連線 28 小時，整個帳號合計；有人開著 App 才計算，一對情侶同時開著只算一份。這是照官方額度算的，沒有實測。上架前要換成付費方案（每月 5 美元起）。
- 解除配對會立刻刪除資料，但 Cloudflare 的還原紀錄會保留 30 天，內容只有密文和傳送時間之類的資訊。隱私權政策要寫到這一點。

### 核心邏輯 `Packages/CoupleCore`

App 端要遵守的規則和已知缺口都在 **`docs/core-guide.md`**，接 App 之前一定要讀。

- 測試涵蓋加解密（和 `docs/test-vectors/v1.json` 逐筆比對）、配對、補收、離線佇列、安靜時段、分享開關、即時通道和推算。
- 還沒和真的伺服器對接過。格式是和伺服器原始碼逐項比對的，第一件事是讓它跟本機伺服器跑一次。
- `DialGeometry` 在 `CoupleCore` 和 `ui` 分支的 `CoupleUI` 都有公開的同名型別，合併時要留一個。

### App 骨架、探針、簽章

- 專案由 `project.yml` 產生，共 7 個 target。**不要直接改 `.xcodeproj`**，它不在版本控制裡。識別碼全部來自環境變數 `APP_BUNDLE_ID`，預設是假的 `dev.example.couple`。
- 首頁、小工具、智慧堆疊按鈕、控制中心按鈕都是**佔位用的示範資料**，外觀和設計稿無關。
- 還沒有的東西：Keychain、和 `CoupleCore` 的串接、配對畫面、位置推播擴充功能的實際內容。
- App 可以用 `-demo -screen <名稱>` 直接開到某個畫面，截圖就是這樣拍的。畫面名稱在 `.github/workflows/app.yml`。
- 上一批截圖裡看到四個小問題：震動頁的標籤、被切掉的時間、通知的邊距、`-end` 截圖沒捲到底。都改了，但還沒有新的截圖可以確認。
- 探針會量：心率間隔、震動、長輪詢、背景喚醒、手錶讀得到哪些健康資料、鎖定時手機讀不讀得到、推播延遲、位置推播權限。紀錄可以從手機分享出來，裡面沒有心率數值，也沒有推播權杖。
- 探針要連到部署好的伺服器：在手機的「網路設定」填網址，再傳到手錶。
- 簽章流程照 `docs/testflight-setup.md`。第一次執行會登記識別碼然後失敗，這是正常的，接著要到網頁手動設定 App Group。

### 介面元件（分支 `ui`，沒有合併）

照目前的設計草案做的 SwiftUI 基礎：顏色、字體、按鈕、24 小時錶盤、其他錶盤、七天範圍列。35 個測試通過，畫出來的圖和設計圖幾乎沒有差別。

- 還沒有在 watchOS 27、真機上執行過，也沒檢查大字級、VoiceOver 和可點區域。
- GitHub 上這個分支最後一次執行顯示失敗，是一個已經刪掉的暫時工作排不到機器；測試和編譯兩項都是成功的。

如果設計大改：
- **留得下來**：圖片產生與比對工具、字體載入、螢幕尺寸、時間文字、按鈕機制、String Catalog 的設定。
- **會作廢**：顏色、B612 字體、文字大小、`DayDial`、`SmallDial` 和跟著它們的測試。

### 畫面設計

- 畫布在主人的 Claude 帳號裡，名稱是「手錶畫面風格」，只有主人打得開。裡面有兩支手錶互傳的原型、第一次設定的流程、全部畫面。
- 沒有帳號也能看：執行 `node tools/design/build.mjs`，用瀏覽器打開 `tools/design/out/preview/X1-two-watches.html`，就是同一個原型。
- 所有畫面的圖在 `docs/design/`，規則、行為和未決定的事在 `docs/design.md`。

## 8. 還沒驗證的假設

這些只能在真機上確認。探針量完之後，如果結果不同，先改 `docs/protocol.md` 再改程式。

- 運動模式下心率約 5 秒一筆。watchOS 27 有開發者回報會中斷。
- 推播先送手機、5 秒後再補送手錶最快。依據是別人用 S12 的實測；直接推手錶會慢約 13 秒。
- 手錶能撐住 25 秒的長輪詢。不穩就改成每 3 秒查詢一次。
- 通知畫面裡、手腕放下時，還能不能震動。
- 錶面放了我們的小工具，每小時約有 4 次背景更新。
- 放棄存檔的運動會不會算進活動圓環。
- 手錶讀不讀得到睡眠與手腕溫度。
- Cloudflare Workers 能直接連 Apple 的推播伺服器。官方沒有保證；不行的話，同一份 TypeScript 可以搬到 Node 主機。

## 9. 踩過的坑

**Apple 平台**（`CLAUDE.md` 沒有寫到的部分）
- iPhone 鎖定約 10 分鐘後就讀不到健康資料，所以平時的健康資料要由**手錶**送。
- 對方無法遠端啟動心率量測，一定要本人先開始。
- 錶面小工具點下去只會打開 App。不開 App 就能送出的只有：智慧堆疊的按鈕、控制中心、通知上的按鈕。
- watchOS 沒有自訂震動（Core Haptics）、對講機、SharePlay、語音辨識。震動只有 14 種固定的。
- Apple 不開放：血壓數值、壓力、準備度、睡眠分數、即時體溫、經期預測。
- 審核規則 5.1.3 限制健康資料的分享對象，沒有明講伴侶算不算。上架前要再和主人討論「查看位置不提示」這件事。

**雲端編譯**
- 免費又有 Xcode 27 的機器只有標籤 `xcode-27`，預設是 27.1，工作流程會改選 27.3。模擬器最高到 27.2。
- 常常排不到機器：等 15 分鐘就會被取消，步驟數是 0。這和程式無關，用 `gh run rerun <編號> --failed` 重跑。
- 新的推送會取消正在跑的那一次，所以改好一批再推。
- 機器只有 3 核心、7 GB。先編譯完再開模擬器，一次只開一台。不要用 XCUITest，在這個映像檔上會卡住。
- 編譯加 50 張截圖約 27 分鐘。

**這台電腦**
- 同時開很多瀏覽器分頁跑測試，分頁會互相凍住。`tools/design/test/all.mjs` 已經改成一個流程一個瀏覽器、最多三個。
- repo 的 commit 身分已設成 GitHub 的 noreply 信箱。換電腦要重新設定，不要用真實信箱。

**可以參考的專案**
- `martinkearn/wiggle-room`（MIT）：沒有 Mac 的簽章流程，沿用要保留授權聲明。
- `jerenrich/crib-service`：Worker 推播到 S12 的實測。沒有授權，只能看做法。
- `thocubeat/lionflow`、`deviantintegral/healthtracker`：GPL，只能看，不能抄。
