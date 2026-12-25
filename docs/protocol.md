# Couple 通訊協定 v1

伺服器、手錶、手機、測試工具都以這份文件為準。要改行為，先改這裡，再改程式。

原則：
- 伺服器只轉送與暫存**密文**，看得到「誰、何時、多大、要不要通知」，看不到內容。
- 手錶只能用 HTTPS（真機會擋 WebSocket），所以即時資料一律用長輪詢。
- 每個寫入動作都可以安全重送：客戶端自帶 ID，伺服器去重。

## 1. 名詞與編碼

| 名稱 | 說明 |
|---|---|
| `coupleId` | 16 個隨機位元組，base64url 無填充（22 字） |
| `member` | `"a"` 是建立者，`"b"` 是加入者 |
| `deviceId` | 16 個隨機位元組，base64url |
| `kind` | `"phone"` 或 `"watch"` |
| `K` | 兩人共用的 32 位元組金鑰，**永遠不送到伺服器** |
| `epoch` | 金鑰版本，從 1 開始，重新配對時加 1 |

- 二進位一律 base64url 無填充；時間一律是 Unix 毫秒整數；ID 是小寫 UUID。
- JSON 用 UTF-8。未知欄位要忽略，未知的事件 `type` 要略過而不是報錯。

## 2. 金鑰與加密

```
subkey(purpose, sender) = HKDF-SHA256(
    ikm  = K,
    salt = utf8(coupleId),
    info = utf8("couple/v1/" + purpose + "/" + sender),
    length = 32)
```

`purpose` 是 `event`、`state`、`live`、`blob`；`sender` 是 `a` 或 `b`。

```
box = base64url( nonce(12) || ciphertext || tag(16) )      // 同 CryptoKit 的 SealedBox.combined
AES-256-GCM(key = subkey, nonce = 隨機 12 位元組, aad = utf8(AAD))
```

| 用途 | AAD |
|---|---|
| event | `couple/v1\|event\|{coupleId}\|{epoch}\|{sender}\|{eventId}` |
| state | `couple/v1\|state\|{coupleId}\|{epoch}\|{sender}\|{slot}` |
| live | `couple/v1\|live\|{coupleId}\|{epoch}\|{sender}\|{session}\|{n}` |
| blob | `couple/v1\|blob\|{coupleId}\|{epoch}\|{sender}\|{blobId}` |

`shared` 這個 state 欄位兩人都能寫，`sender` 用最後寫入的人。

配對確認碼（兩支手機要顯示相同的六位數）：

```
sas = HKDF-SHA256(ikm = K, salt = utf8(coupleId), info = "couple/v1/sas", length = 4)
code = (sas 以 big-endian uint32 解讀) mod 1000000，補零到六位
```

限制：沒有前向保密；伺服器仍看得到時間與大小。

## 3. 配對

1. A 的手機呼叫 `POST /v1/couples`，取得 `coupleId`、自己的裝置憑證與一次性的恢復密鑰登記。
2. A 產生 X25519 金鑰對與 32 位元組的 `inviteSecret`，呼叫 `POST /v1/invites` 取得 `inviteId`（15 分鐘有效、只能用一次）。
3. A 顯示 QR 或分享連結，祕密只放在 `#` 之後，不會送到任何伺服器：
   `couple://invite#v=1&i={inviteId}&k={A 的公鑰}&s={inviteSecret}&n={A 的名字}`
   `n` 是百分號編碼的 UTF-8，可省略，只用來顯示「某某邀請你」。對方不在身邊時，把同一段文字傳過去，對方在 App 裡貼上。
4. B 掃描後產生 `K`，用 HPKE 封給 A，呼叫 `POST /v1/invites/claim`。
   - 套件：DHKEM(X25519, HKDF-SHA256)、HKDF-SHA256、ChaCha20Poly1305，PSK 模式
   - `psk = inviteSecret`、`pskId = utf8(inviteId)`、`info = utf8("couple/v1/pair")`、`aad = utf8(coupleId)`
   - 明文是 `K`（32 位元組）；`sealed = base64url(enc(32) || ciphertext)`
5. A 從 `GET /v1/invites/{inviteId}` 取得 `sealed`，解開得到 `K`，呼叫 `POST /v1/invites/confirm`。解不開就取消邀請。
6. B 從同一個 GET 看到 `confirmed`，配對完成。兩邊顯示六位確認碼。

`claim` 的回應遺失時可以重送，內容必須完全相同，會拿到新的憑證；內容不同就回 `409`。邀請過期、取消或不存在時一律回 `404`。

自己的手錶：手機呼叫 `POST /v1/devices` 取得手錶專用憑證，再用 WatchConnectivity 把憑證、`K`、`epoch` 傳給手錶。

換手機：
- iCloud 鑰匙圈同步 `{coupleId, member, K, epoch, recoverySecret}`，新手機用 `POST /v1/recover` 換到新憑證。
- 沒有鑰匙圈：對方呼叫 `POST /v1/invites` 並帶 `"replace": "a"` 或 `"b"`，走一次配對；完成後舊裝置全部失效、`epoch` 加 1。

## 4. 驗證

`Authorization: Bearer {coupleId}.{deviceId}.{secret}`，`secret` 是 32 位元組 base64url。伺服器只存 `SHA-256(secret)`。

Worker 用 `coupleId` 找到對應的 Durable Object，由它驗證。

## 5. 端點

錯誤格式：`{"error":{"code":"...","message":"..."}}`

| 狀態 | code | 客戶端該做什麼 |
|---|---|---|
| 400 | `bad_request` | 不重送 |
| 401 | `unauthorized` | 停止輪詢，顯示需要重新配對 |
| 403 | `forbidden` | 不重送 |
| 404 | `not_found` | 不重送 |
| 409 | `conflict` | 邀請已用過，或已經有兩個人 |
| 409 | `stale_epoch` | 金鑰已經換新：等拿到新的 `K`，重新加密後再送 |
| 409 | `stale_settings` | 分享設定已經改過：重抓 `settings`，依新的設定重算後再送 |
| 410 | `unpaired` | 清除本機資料，回到配對畫面 |
| 413 | `too_large` | 不重送 |
| 429 | `rate_limited` | 依 `Retry-After` 秒數重送 |
| 5xx | `server_error` | 指數退避重送 |

只有帶著上面 `code` 的 4xx 才算數。沒有 `code` 的 4xx 來自中間的代理或錯的網址，當成連線失敗，退避後重送。

寫入時的 `epoch` 必須是目前這一版：比較舊回 `stale_epoch`，比較新回 `bad_request`。已經存進去的事件重送時照樣回原本的 `seq`，不看 `epoch`。

### 配對與裝置

| 端點 | 請求 | 回應 |
|---|---|---|
| `POST /v1/couples` | `{signupCode, recoveryHash, device:{kind}}` | `201 {coupleId, member:"a", deviceId, token, epoch}` |
| `POST /v1/invites` | `{replace?}` | `201 {inviteId, expiresAt}` |
| `POST /v1/invites/claim`（免驗證） | `{inviteId, sealed, recoveryHash, device:{kind}}` | `201 {coupleId, member, deviceId, token, epoch}`，`epoch` 是新的 `K` 要用的版本；確認前這個憑證只能讀邀請狀態 |
| `GET /v1/invites/{inviteId}?wait=20` | | `{status:"open"\|"claimed"\|"confirmed"\|"cancelled"\|"expired", sealed?}`，`sealed` 只給邀請人 |
| `POST /v1/invites/confirm` | `{inviteId}` | `{status:"confirmed", epoch}` |
| `POST /v1/invites/cancel` | `{inviteId}` | `{status:"cancelled"}` |
| `POST /v1/devices` | `{kind:"watch"}` | `201 {deviceId, token}`，同一人舊的手錶憑證失效 |
| `POST /v1/recover`（免驗證） | `{coupleId, member, recoverySecret, device:{kind:"phone"}}` | `201 {deviceId, token, epoch}`，同一人舊的手機憑證失效 |
| `PUT /v1/devices/me/push` | `{alert?, widgets?, location?, liveStart?, environment}` | `204`；值是 hex token，`null` 代表刪除；`environment` 是 `sandbox` 或 `production` |
| `GET /v1/couple` | | `{member, epoch, paired, partner:{devices:[{kind,lastSeenAt}]}, now}` |
| `DELETE /v1/couple` | | `204`，立即刪除全部資料；之後雙方都收到 `410` |

`lastSeenAt` 是這個裝置最近一次**開著 App** 的時間：只算沒有 `peek` 的 `GET /v1/events` 和讀寫即時通道。上傳資料、通知擴充功能、小工具都不算，所以 App 在背景被喚醒時也要用 `peek=1`。

`inviteId = {coupleId}.{16 個隨機位元組}`，讓 Worker 能找到對應的物件。`recoveryHash = base64url(SHA-256(recoverySecret))`。

### 事件（有順序、會補收）

`POST /v1/events`
```json
{ "id": "uuid", "epoch": 1, "notify": "touch", "later": 1798241400000, "box": "..." }
```
回應 `{"seq": 42}`。同一個 `id` 重送會得到相同的 `seq`。`box` 解碼後上限 64 KB。

`later` 可省略，是對方安靜時段結束的時間。發送端從對方的 `profile` 算出來；伺服器看不到安靜時段，只看得到這個時間。
- 在那之前不送通知，但對方打開 App 還是會立刻收到；更新小工具的靜默推播照常送。
- 時間到了還沒有回條的，合併成一則通知（第 6 節「早上的通知」）。
- `urgent` 與 `silent` 不理會它；已經過去的時間等於沒有；超過 24 小時以後的回 `400`。

| `notify` | 伺服器行為 |
|---|---|
| `touch` | 走第 6 節的觸碰路徑 |
| `message` | 同上，通知文字不同 |
| `urgent` | 同時推手機與手錶，時效性通知 |
| `silent` | 不通知，只更新小工具 |

`GET /v1/events?after=41&wait=25&limit=50`
```json
{ "items": [
    {"seq":42,"kind":"event","id":"...","sender":"a","epoch":1,"notify":"touch","box":"...","at":1798214576742},
    {"seq":43,"kind":"receipt","eventId":"...","device":"watch","at":1798214577100}
  ],
  "latest": 43, "stateRev": 17, "now": 1798214577200 }
```
- 沒有新項目時最多等 `wait` 秒（上限 25）；有新事件**或** `stateRev` 改變就立刻回應。
- 帶 `stateRev=17` 查詢參數時，伺服器用它判斷狀態是否有變。對方改 `settings` 時，你看到的 `stateRev` 不會動，所以看不出對方剛改過分享設定。
- 帶著 `after=N` 來輪詢，代表這個裝置已收到 N 以前的全部事件。伺服器對每個事件只在對方**第一次**收到時產生一筆 `receipt`。
- 帶 `peek=1` 只看不確認：不產生 `receipt`、不等待，也不會打斷同一個裝置正在進行的長輪詢。通知擴充功能與小工具一律用它，例如 `after={seq-1}&limit=1&peek=1` 取回單一事件。
- `items` 包含自己送出的事件，以及兩個人的 `receipt`。

`POST /v1/receipts` `{"ids":["..."]}`：通知擴充功能收到推播後回報，回應 `204`。

事件保留 180 天或 5000 筆，先到為準。

### 狀態（只留最新值）

| 端點 | 說明 |
|---|---|
| `PUT /v1/state/{slot}` | `{epoch, at, settings?, box}` → `{rev}`；`at` 比現有的舊就忽略，回現有 `rev` |
| `GET /v1/state?since={rev}` | `{rev, slots:[{sender, slot, rev, epoch, at, box, deleted?}]}`，包含兩人的，但對方的 `settings` 不會出現 |
| `DELETE /v1/state/{slot}?at={ms}` | → `200 {rev}`；只能刪自己的，立即生效；`at` 必填，比現有的舊就忽略 |

`slot`：`profile`、`settings`、`health`、`trend`、`location`、`mood`、`cycle`、`shared`。`box` 解碼後上限 64 KB。

`at` 比伺服器時間快超過 1 分鐘時，會被拉回到 1 分鐘後，避免時鐘不準的裝置把後面的值全部擋掉。

**分享開關由伺服器把關。** `health`、`trend`、`location`、`cycle` 的 `PUT` 必須帶 `settings`：這份內容是依哪一版分享設定算出來的，填那一版 `settings` 在伺服器上的 `at`（可能被上面那條規則拉回過，所以寫入後要讀回來）。伺服器上的設定比較新，或根本還沒有設定時，回 `409 stale_settings`。漏帶 `settings` 回 `400`；`settings` 被刪掉等於什麼都沒分享。所以手機關掉一項之後，手錶不能再照舊的設定把它傳出去；沒有做過設定的人什麼都傳不出去。

關掉一項的順序：先 `PUT settings`，再 `GET /v1/state` 讀回伺服器上的值，把 `health` 與 `trend` 去掉那一項後重傳，或 `DELETE` 整個 `location`、`cycle`。重傳與刪除的 `at` 用**讀回來那一份的 `at` 加 1**，不用自己的時鐘：另一支裝置的時鐘可能比較快，用自己的時間會被當成舊資料忽略，對方就會繼續看到已經關掉的項目。

### 檔案

`PUT /v1/blobs/{blobId}`（本文是加密後的二進位，上限 512 KB）→ `204`；`GET /v1/blobs/{blobId}` → 二進位。保留 180 天，總量上限 200 MB，超過先刪最舊的。

### 即時通道（不落地）

- `session` 是 1–64 個 `A-Z a-z 0-9 _ -`。同一場活動每個人只用一支裝置發送。
- `POST /v1/live/{session}` `{"n": 1798214576742, "epoch": 1, "box": "..."}` → `204`。`box` 解碼後上限 4 KB。`n` 是發送裝置的時鐘毫秒，而且一定比上一筆大（相同就加 1），App 重新啟動後也不會倒退。接收端不收重複的 `n`，也不收比目前最大值早 5 秒以上的。
- `GET /v1/live/{session}?after={cursor}&wait=20` → `{"items":[{"c":12,"sender":"b","n":7,"epoch":1,"box":"...","at":...}], "cursor":12, "now":...}`，只回對方的項目。
- 只存在記憶體，每人最多保留最近 60 筆；2 分鐘沒有人發送或讀取就清掉。伺服器失去記憶體後 `cursor` 會從頭開始，客戶端以回應裡的 `cursor` 為準。

### 位置查詢

`POST /v1/location/request` → 一律回 `202 {}`。伺服器對對方手機送 `location` 推播（兩次至少間隔 45 秒），對方上傳後 `stateRev` 會改變。**不通知對方被查看**；對方關閉分享時也同樣回 `202`，查看的人只會看到沒有更新。

### 檢查用（免配對）

- `GET /healthz` → `{"ok":true,"protocol":1}`。加 `wait=25` 時過那麼多秒才回答（上限 25）；再加 `stream=1` 時改成每 5 秒送一小段，到時間結束。真機探針用它量手錶能不能撐住長輪詢。

## 6. 推播

| 種類 | `apns-push-type` | `apns-topic` |
|---|---|---|
| 手機通知 | `alert` | `{bundleId}` |
| 手錶通知 | `alert` | `{bundleId}.watchkitapp` |
| 手機小工具 | `widgets` | `{bundleId}.push-type.widgets` |
| 手錶小工具 | `widgets` | `{bundleId}.watchkitapp.push-type.widgets` |
| 位置 | `location` | `{bundleId}.location-query` |

**觸碰路徑**
1. 對方手錶正在長輪詢：直接回應，2.5 秒內沒有確認收到才進入第 2 步。
2. 推對方**手機**。手機鎖著時系統會轉到手錶。
3. 5 秒內沒有回條，再推對方手錶，`apns-collapse-id` 相同。

`apns-collapse-id` 一律是事件的 `id`。系統把它當成通知的 `request.identifier`，所以在 App 裡看過的事件，可以用 `removeDeliveredNotifications(withIdentifiers:)` 收掉通知。

不要一開始就推手錶：系統會先等手機最多約 13 秒，反而更慢。路徑要能用設定切換，因為真機探針可能推翻這個順序。

通知內容（伺服器只放通用文字，擴充功能解密後改寫）：
```json
{ "aps": { "alert": {"title-loc-key":"push.touch.title","loc-key":"push.touch.body"},
           "mutable-content": 1, "category": "TOUCH", "thread-id": "couple", "sound": "default" },
  "e": {"seq":42,"id":"...","s":"a","ep":1,"at":1798214576742,"b":"box"} }
```
`at` 是伺服器收到這個事件的時間，用來量推播花了多久。整包超過 4096 位元組時省略 `b`，由擴充功能用 `GET /v1/events` 加 `peek=1` 取回。擴充功能解密後依內容改寫文字與 `category`，再用 `POST /v1/receipts` 回報收到。

`message` 與 `urgent` 的文字鍵值和 `category` 照同一個規則：`push.message.*` 配 `MESSAGE`，`push.urgent.*` 配 `URGENT`。

**早上的通知**：`later` 到了，把同一位收件人已到期、還沒有回條的事件（包含更早幾晚的）合併成一則，照觸碰路徑送出。`category` 是 `MORNING`，`title-loc-key` 是 `push.morning.title`，`loc-key` 是 `push.morning.body`，`loc-args` 是 `["次數"]`（字串，所以 App 的文字要用 `%@`）；`e` 是其中最新的一筆，另外加上 `"c": 次數`。擴充功能取回這一晚的事件後，一次回報全部。都有回條了就不送。

**收件人自己也要把關**：對方手上的 `profile` 可能是舊的，所以擴充功能在自己的安靜時段收到 `touch`、`message` 時，要改成 `interruptionLevel = .passive` 而且沒有聲音。`urgent` 不受安靜時段影響。

- 簽章用 ES256，權杖快取 45 分鐘，全站共用一份（Apple 會拒絕太頻繁更換的權杖）。
- 收到 `410` 或 `BadDeviceToken` 就刪掉那個 token。
- 小工具推播合併處理，同一裝置至少間隔 15 分鐘。

## 7. 事件內容（解密後）

```json
{ "v": 1, "type": "touch", "at": 1798214576742, "body": { } }
```

| `type` | `notify` | `body` |
|---|---|---|
| `touch` | touch | `{"p":[0,180,900],"re":"回覆的事件 id，可省略"}`，毫秒位移，最多 24 下、6 秒內、間隔至少 100 |
| `beat` | message | `{"bpm":[72,73],"step":1000}`，心跳片段，最長 30 秒 |
| `live` | touch | `{"s":"session","k":"heart"\|"hold"\|"breathe"\|"workout"\|"date"}`，邀請加入即時通道，2 分鐘內有效。對方在安靜時段時，只有正開著 App（`lastSeenAt` 在 30 秒內）才送，而且用 `silent` |
| `mood` | message | `{"m":"calm","t":"選填文字，60 字內"}`，`m` 的值見下方 |
| `doodle` | message | `{"ar":838,"s":[{"c":0,"w":6,"p":[x,y,t]}]}`，座標 0–1000，`t` 是距開始的毫秒，點連續攤平；`ar` 是畫布寬除以高再乘 1000，`w` 是筆寬，和 x 同一個尺度；`c` 是 0 米白、1 紅、2 藍 |
| `voice` | message | `{"blob":"blobId","ms":5300,"w":[12,40,88]}`，AAC 單聲道，最長 30 秒；`w` 是音量輪廓，最多 60 個 0–100 的整數，可省略 |
| `arrive` | message | `{"place":"home","name":"家"}` |
| `alert` | urgent | `{"k":"hr.high"\|"hr.low"\|"rhythm"\|"fall","v":132,"at":0}` |
| `card` | message | 約會卡片，階段 5 定義 |

心情 `m`：`calm` 平靜、`happy` 開心、`miss` 想你、`excited` 興奮、`relaxed` 放鬆、`focused` 專心、`tired` 累了、`nervous` 緊張、`sad` 難過、`annoyed` 煩躁、`angry` 生氣、`unwell` 不適。不認得的值顯示成沒有心情。

## 8. 即時通道內容（解密後）

| `k` | 內容 |
|---|---|
| `join` | `{"k":"join","at":0}`，接受邀請，畫面立刻進入「一起」 |
| `later` | `{"k":"later","at":0}`，現在不方便；邀請的人看到「晚點找你」，不算拒絕 |
| `hr` | `{"k":"hr","bpm":72,"at":0}`，約每 5 秒一筆 |
| `hold` | `{"k":"hold","down":true,"at":0}` |
| `breathe` | `{"k":"breathe","start":0,"p":[4000,2000,6000]}`，依序是吸氣、停住、吐氣的毫秒；`start` 是伺服器時間 |
| `move` | `{"k":"move","bpm":130,"m":1520,"kcal":88,"at":0}` |
| `cheer` | `{"k":"cheer","at":0}` |
| `bye` | `{"k":"bye"}`，離開 |

邀請的流程：發出 `live` 事件 → 邀請的人在通道裡等 → 對方送 `join` 或 `later` → 任何一方送 `bye` 結束。`date`（約會）只用到 `join`／`later`／`bye`，之後兩支手錶各自記錄。

播放規則：
- 接收端依 `bpm` 自己打拍子，不逐拍傳送。
- **量測心率時不能震動**（震動會暫停量測），所以按住螢幕才播放，放開就繼續量。
- 15 秒沒有新的 `hr`，畫面要顯示「重新連線」，不能繼續假裝有心跳。

## 9. 狀態內容（解密後）

`health`：只放本人有開啟分享的項目，每項都有自己的量測時間。
```json
{ "v":1,
  "hr":{"v":72,"at":0}, "rhr":{"v":58,"at":0}, "hrv":{"v":45,"k":"rmssd","at":0},
  "spo2":{"v":97,"at":0}, "resp":{"v":14.5,"at":0}, "temp":{"v":0.2,"at":0},
  "sleep":{"start":0,"end":0,"core":258,"deep":64,"rem":110,"awake":10,"st":[["c",35],["d",42],["r",21]]},
  "steps":{"v":6120,"at":0}, "hours":{"d":"2026-12-26","steps":[0,0,0],"at":0}, "rings":{"move":[320,500],"ex":[20,30],"stand":[8,12],"at":0},
  "noise":{"v":61,"at":0}, "light":{"v":34,"at":0} }
```
`temp` 是與個人基準的差（°C）；`noise` 是 dBA；`light` 是當天在日光下的分鐘數。`sleep` 的長度單位是分鐘，`st` 從 `start` 起依序列出階段與分鐘數：`c` 核心、`d` 深層、`r` 快速動眼、`w` 清醒、`a` 沒有分階段的睡眠，可省略。`hours.steps` 是本人當地日期 `d` 的每小時步數，固定 24 個整數，還沒到的時段填 0；它跟著 `steps` 的分享開關。

| slot | 內容 |
|---|---|
| `settings` | `{"v":1,"share":["hr","rhr","hrv","sleep","steps","rings","spo2","resp","temp","noise","light","alert","location","cycle"]}`，列出打開的項目，沒有列出就是關閉；預設是空的。`alert` 是異常提醒，`location` 也管到家通知。只有本人的裝置讀得到 |
| `trend` | `{"v":1,"days":[{"d":"2026-12-26","hr":74,"sleep":432,"rhr":58,"hrv":48,"steps":6120,"spo2":97,"resp":14.5,"temp":0.2}]}`，最多 7 天，`hr` 是當天平均；沒有分享或沒有資料的項目省略 |
| `location` | `{"v":1,"lat":0,"lon":0,"acc":12,"at":0}` |
| `mood` | `{"v":1,"m":"calm","at":0}` |
| `cycle` | `{"v":1,"last":[{"start":"2026-12-01","end":"2026-12-05"}],"next":{"start":"2026-12-29","range":3}}`，`next` 是推算 |
| `profile` | `{"v":1,"name":"暱稱","tz":"Asia/Taipei","quiet":["23:00","07:30"]}`，`tz` 變了要重送；安靜時段用這個時區判斷 |
| `shared` | `{"v":1,"since":"2024-05-20","dates":[{"id":"...","name":"...","date":"...","yearly":true}]}` |

## 10. 限制值

| 項目 | 值 |
|---|---|
| 每個裝置寫入 | 每分鐘 60 次（即時通道每秒 5 次） |
| 同時長輪詢 | 每個裝置每種 1 個，新的會讓舊的立刻結束 |
| 時鐘 | 客戶端用 `now` 與往返時間估計誤差，同步呼吸以伺服器時間為準 |
