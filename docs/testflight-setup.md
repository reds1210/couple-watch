# TestFlight 設定步驟

這份文件給 Apple 開發者帳號的擁有者看。做完一次之後，每次要發測試版，只要在 GitHub 按「Run workflow」並核准。

目前驗證到哪裡：流程照 Apple 的文件寫成，用自簽憑證和模擬的 API 在 GitHub 上演練過憑證匯入、描述檔設定與封存。向 Apple 申請憑證、真正的簽署和上傳，要等有帳號才能驗證。

**這個 repo 是公開的。** 下面出現的金鑰、Team ID、憑證都只能放在 GitHub Secrets，不要貼進 commit、issue 或對話。

## 1. 加入 Apple Developer Program

1. 到 <https://developer.apple.com/programs/> 用個人身分加入，每年 US$99。
2. 個人帳號的憑證名稱裡有你的真實姓名。發佈腳本不會把它印在公開的執行紀錄裡。
3. 登入 App Store Connect，在 Business 接受最新的合約，否則不能新增 App。

## 2. 決定識別碼

選一個基本識別碼，例如 `com.example.couple`。**第一次上傳之後就不能再改**，而且拿到 App 的人都看得到它，不要放真實姓名。

其他六個識別碼都由它產生：

| 識別碼 | 用途 |
|---|---|
| `{基本}` | iPhone App |
| `{基本}.widgets` | iPhone 小工具 |
| `{基本}.notify` | iPhone 通知擴充功能 |
| `{基本}.location` | 位置推播擴充功能 |
| `{基本}.watchkitapp` | 手錶 App |
| `{基本}.watchkitapp.widgets` | 手錶複雜功能與智慧型堆疊 |
| `{基本}.watchkitapp.notify` | 手錶通知擴充功能 |

## 3. 建立 App Store Connect API 金鑰

1. App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys。
2. 按新增，名稱隨意，Access 選 **Admin**，建立憑證與描述檔需要這個權限。
3. 下載 `.p8` 檔。**只能下載一次。** 記下 Key ID 與頁面上方的 Issuer ID。

這支金鑰能管理整個帳號。如果外洩，立刻在同一頁按 Revoke。

## 4. 建立發佈憑證（在自己的電腦做一次）

需要 Node 22 以上與 OpenSSL。Windows 請用 Git Bash，兩個指令都能直接用。資料夾放在 repo 外面：

```bash
export ASC_KEY_ID=金鑰的ID
export ASC_ISSUER_ID=Issuer的ID
export ASC_KEY_PATH=~/Downloads/AuthKey_金鑰的ID.p8
node scripts/signing/appstoreconnect.mjs certificate ~/couple-signing
```

腳本會產生私密金鑰、向 Apple 申請一張 Apple Distribution 憑證，並寫出 `distribution.p12.base64` 與 `password.txt`。它不會撤銷任何既有的憑證；一個帳號的發佈憑證數量有上限，額滿時 Apple 會拒絕，要自己到網頁上決定撤銷哪一張。如果帳號裡已經有別的 App 在用的憑證，撤銷前先想清楚。

## 5. 設定 GitHub

1. Repo → Settings → Environments → New environment，名稱 `testflight`。
2. 在 Deployment branches and tags 選 Selected branches，只允許 `main`，這樣其他分支的程式讀不到這些祕密。
3. 勾選 Required reviewers，加入你自己，不要勾 Prevent self-review。這樣每次發佈都要你按下核准才會開始。
4. 加入七個 Environment secrets：

```bash
gh secret set APP_BUNDLE_ID --env testflight --body "com.example.couple"
gh secret set DEVELOPMENT_TEAM --env testflight --body "你的TeamID"
gh secret set ASC_KEY_ID --env testflight --body "$ASC_KEY_ID"
gh secret set ASC_ISSUER_ID --env testflight --body "$ASC_ISSUER_ID"
gh secret set ASC_KEY_P8 --env testflight < "$ASC_KEY_PATH"
gh secret set DISTRIBUTION_P12_BASE64 --env testflight < ~/couple-signing/distribution.p12.base64
gh secret set DISTRIBUTION_P12_PASSWORD --env testflight < ~/couple-signing/password.txt
```

Team ID 在 <https://developer.apple.com/account> 的 Membership details。設定完把 `~/couple-signing` 的內容存進密碼管理工具，再刪掉資料夾。

## 6. 只能在網頁上做的事

先執行一次 `testflight` workflow，不要勾選 `location_push`。它會登記六個識別碼（`.location` 除外），開啟推播、App Groups 與 HealthKit，然後在封存時失敗，因為下面這些還沒做。接著到 [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources) → Identifiers：

1. **App Group**：按新增 → App Groups，識別碼填 `group.{基本}`。
2. **把群組指定給每一個識別碼**：逐一打開 App ID，在 App Groups 旁按 Configure，勾選剛才的群組並儲存。
3. **位置推播**：這是需要 Apple 核准的功能，不保證通過。
   - 打開 `{基本}` → Capability Requests 分頁 → Location Push Service Extension → Request，說明這是兩個人互相同意分享位置的 App。
   - 核准之前，執行 workflow 時不要勾選 `location_push`，其他功能照樣可以測試。
   - 核准之後，勾選 `location_push` 執行一次，讓腳本登記 `{基本}.location`（這次會失敗）。再到 `{基本}` 與 `{基本}.location` 的 Capabilities 分頁開啟位置推播，並把群組也指定給 `{基本}.location`，然後重新執行。
4. **App 紀錄**：App Store Connect → Apps → 新增 → New App。平台選 iOS（手錶 App 包含在裡面），主要語言選繁體中文，Bundle ID 選 `{基本}`。

改過 App ID 的功能之後，舊的描述檔會失效。腳本下次執行時會自動換新的，不用手動處理。

## 7. 發佈測試版

1. GitHub → Actions → testflight → Run workflow，然後在同一頁按 Review deployments 核准。
2. 成功後等幾分鐘，App Store Connect → Apps → TestFlight 會出現新的版本。
3. **出口合規**：App Store Connect 會問 App 有沒有使用加密。這個 App 用 AES-GCM 與 HPKE 做端對端加密，這是你要自己對美國法規做的聲明，所以專案沒有替你填。確定答案之後，可以把 `ITSAppUsesNonExemptEncryption` 加進 `project.yml`，以後就不會每次都問。
4. **測試人員**：在 Users and Access 把兩個人都加成 App Store Connect 使用者，再放進 TestFlight 的 Internal Testing 群組。內部測試不用等 Apple 審查。

伺服器要送推播，還需要另一支 APNs 金鑰：Certificates, Identifiers & Profiles → Keys → 新增 → Apple Push Notifications service。它放在 Cloudflare Secrets，不是這裡。

## 8. 之後的維護

- 憑證一年到期，之後就不能再上傳新版本。到期前重做第 4 步，再更新兩個 `DISTRIBUTION_P12_*` 祕密。如果 Apple 說數量已滿，要先在網頁上撤銷舊的那張。
- TestFlight 的每個版本 90 天後失效，要重新發佈。
- 描述檔由腳本管理，名稱是 `Couple CI {識別碼}`。它只會刪除自己建立的描述檔。

## 9. 常見錯誤

| 訊息 | 原因與做法 |
|---|---|
| `doesn't include the com.apple.security.application-groups entitlement` | 第 6 步的群組還沒有指定給那個識別碼 |
| `doesn't include the com.apple.developer.location.push entitlement` | 還沒有核准或開啟位置推播，先取消勾選 `location_push` |
| `The certificate in the GitHub secret does not exist` | 憑證被撤銷，或換了帳號，重做第 4 步 |
| 上傳時說找不到 App | 第 6 步的 App 紀錄還沒有建立 |
| `failed with 403` | API 金鑰不是 Admin，或有新的合約要接受 |
