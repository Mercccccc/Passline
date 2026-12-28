# App Review Notes, App Privacy Labels, Export Compliance & Content Rights

> Copy-paste reference for App Store Connect submission of **Passline (`cn.mercwhl.Passline`)**.

---

## 1. App Review Information

- **Sign-In Required**: **No** *(Passline requires no account, login, or server authentication.)*
- **Contact Information** *(confirm/update in ASC before submitting)*:
  - **First Name / Last Name**: *(User to confirm legal name)*
  - **Phone Number**: *(User to confirm)*
  - **Email Address**: `mercccccc02@gmail.com` *(or preferred support email)*

### App Review Notes *(Ready to Paste in English)*

```text
Thank you for reviewing Passline!

1. Quick Demo (No Account / No Setup Required):
Passline is an offline-first travel voucher wallet and timeline. No login or account is needed.
On first launch (Timeline or Trips tab), tap the "Load Sample Trip" button (or "先看看「关西温泉与铁道行」示例" in Chinese) to immediately populate a realistic multi-day trip demonstrating:
- Printed wall-clock destination timeline (exact time, all-day, multi-day hotel stay pinning, and flexible passes)
- 1-tap fullscreen high-contrast barcode presentation with automatic brightness boost and multi-QR swipe (try the express train or onsen voucher)
- No-barcode confirmation code + door PIN presentation (try the hotel voucher)
- One-tap copy and Apple Maps / Google Maps navigation (replaced with Apple Maps / Amap 高德地图 in China Mainland)

2. Offline-First & Optional Cloud AI (BYOK — Outside China Mainland Only):
Passline works 100% offline and on-device out of the box using Vision barcode detection, Vision OCR, local heuristics, PDFKit, native .pkpass parsing, and Apple on-device FoundationModels (when supported by device/OS).
Outside China Mainland (!CHN), advanced users may optionally configure their own OpenAI-compatible or Google Gemini API key (stored solely in iOS Keychain). No data is sent to any external AI provider unless the user explicitly enters their own API key and accepts the third-party data sharing consent disclosure. An "OCR text only" privacy toggle is also provided. Passline contains no external signup or purchase links.

3. China Mainland (CHN) Regional Compliance Note:
- MIIT / zh-Hans App Name: The official China Mainland (`zh-Hans`) and MIIT-filed Chinese App Name is "途票夹" (English storefront remains "Passline - Travel Pass Wallet").
- Third-Party Cloud AI Disabled in CHN: When running on the China Mainland App Store storefront (Storefront.current?.countryCode == "CHN", with Locale fallback when storefront is unavailable), optional third-party BYOK cloud AI is completely disabled at both the UI layer (Settings BYOK controls and cloud re-parse actions are hidden) and the network layer (CloudBYOKParser refuses outbound requests). Only 100% offline Vision OCR/barcodes, local heuristics, PDFKit, .pkpass parsing, and Apple's on-device FoundationModels run in China Mainland.
- No AIGC Service in China Mainland: Passline operates no backend and provides no generative AI / AIGC service in China Mainland (App Store Connect App Compliance → AIGC = No).
- China Mainland Maps Handoff: In China Mainland (CHN), Google Maps handoff is replaced with Apple Maps and Amap (高德地图) so all venue navigation links work reliably without unreachable services.
- iCloud Sync (GCBD): iCloud sync uses Apple's CloudKit Private Database (`iCloud.cn.mercwhl.Passline`), which Apple automatically routes via GCBD (云上贵州) for China Mainland Apple Accounts, with zero developer access and no public UGC/messaging.

4. Background Mode (`remote-notification`):
`UIBackgroundModes: remote-notification` is declared strictly for SwiftData + CloudKit Private Database silent sync (`iCloud.cn.mercwhl.Passline`). The app does not send marketing or user-facing push notifications.

5. Testing Extensions, Widgets & Live Activities:
- Share Extension ("Save to Passline" / "存入途票夹"): Share any photo, PDF, .pkpass file, URL, or text snippet from Photos, Files, Safari, or Notes to Passline.
- Camera Scanner: Tap "+" → Camera Barcode Scanner to scan any QR/barcode on screen or paper.
- Home/Lock Screen Widgets: Add the Passline "Next Travel Voucher" widget; tapping it deep-links directly into fullscreen code mode (`passline://voucher/<id>?present=code`).
- Live Activities (Dynamic Island / Lock Screen): Open any voucher (e.g., from the Sample Trip) and tap "Pin to Dynamic Island / Lock Screen". Live Activities are local-only (`pushType: nil`).
- Companion Sharing: Use the trip or voucher top-right menu → "Export & Share (.travelpack)" to export/re-import an offline trip archive.
```

---

## 2. App Privacy ("Nutrition Labels") Mapping

### Underlying Technical Facts (Verified in Code)
- **Developer Backend**: None.
- **Third-Party SDKs**: None (100% Apple first-party frameworks).
- **Tracking / IDFA / ATT**: None.
- **Local & iCloud Data**: Stored in local SwiftData (App Group `group.cn.mercwhl.Passline`) and synced only to the user's private CloudKit container (`iCloud.cn.mercwhl.Passline`). Per Apple's App Privacy guidelines, data stored solely on-device or in the user's private iCloud database is **not collected** by the developer.
- **Optional BYOK Cloud AI (`CloudBYOKParser.swift`)**: Disabled unless the user enters their own API key and grants consent. When triggered, sends compressed voucher preview JPEGs (`Photos or Videos`, unless user enables "OCR text only") and extracted voucher text/filename/URL (`Other User Content`) directly from device to the user's configured provider (`api.openai.com`, `generativelanguage.googleapis.com`, or custom Base URL).

### Recommended App Store Connect Questionnaire Answers

Choose **Option A (Conservative / Recommended for strict Guideline 5.1.2 review)** or **Option B (Minimal)**:

#### Option A — Conservative Declaration *(Recommended)*
- **"Do you or your third-party partners collect data from this app?"** → **Yes**
- Select **only** these two data types:
  1. **User Content → Photos or Videos**
     - Used for: **App Functionality**
     - Linked to user's identity? **No**
     - Used for tracking? **No**
  2. **User Content → Other User Content**
     - Used for: **App Functionality**
     - Linked to user's identity? **No**
     - Used for tracking? **No**
- All other categories (Contact Info, Health & Fitness, Financial Info, Location, Browsing History, Search History, Identifiers, Purchases, Usage Data, Diagnostics, Sensitive Info): **Not Collected**.

#### Option B — Minimal Declaration *(Alternative)*
- **"Do you or your third-party partners collect data from this app?"** → **No, we do not collect data from this app** *(relies on Apple's Optional Disclosure criteria: zero developer collection, strictly optional user-initiated transfer to user's own API account, no tracking, no advertising)*.
- If selecting Option B, keep the in-app BYOK disclosure/consent dialog and the Privacy Policy's Section 4 intact so App Review can verify full Guideline 5.1.2(i) transparency.

### Required Reason APIs (`PrivacyInfo.xcprivacy`)
- `NSPrivacyTracking`: `false`
- `NSPrivacyTrackingDomains`: `[]`
- `NSPrivacyCollectedDataTypes`: `[]`
- `NSPrivacyAccessedAPITypes`:
  - `NSPrivacyAccessedAPICategoryUserDefaults`: Reasons `CA92.1` (app-local preferences) and `1C8F.1` (App Group shared `UserDefaults(suiteName: "group.cn.mercwhl.Passline")` for `AIConfiguration` / settings).

---

## 3. Export Compliance

- **Does your app use encryption?** → **Yes** *(standard Apple OS HTTPS/TLS via `URLSession`, iOS Keychain via `Security.framework`, and Apple CloudKit)*
- **Does your app qualify for any of the exemptions provided in Category 5, Part 2 of the U.S. Export Administration Regulations?** → **Yes** *(limited exclusively to standard encryption provided by Apple operating systems; zero custom/proprietary cryptographic algorithms; `ZipArchive.swift` uses unencrypted DEFLATE + CRC32)*
- **`Info.plist` key**: `ITSAppUsesNonExemptEncryption = NO` (`<false/>`), which eliminates manual compliance prompts on each TestFlight and App Store upload.

---

## 4. Content Rights

- **Does your app contain, show, or access third-party content?** → **No**
  *(Passline does not embed, stream, or distribute third-party copyrighted content; users import only their own personal travel documents and passes.)*

---

## 5. Age Rating Questionnaire (`4+`)

| Question | Answer |
| --- | --- |
| Cartoon or Fantasy Violence | None |
| Realistic Violence | None |
| Prolonged Graphic or Sadistic Realistic Violence | None |
| Profanity or Crude Humor | None |
| Mature/Suggestive Themes | None |
| Horror/Fear Themes | None |
| Medical/Treatment Information | None |
| Alcohol, Tobacco, or Drug Use or References | None |
| Simulated Gambling | None |
| Sexual Content and Nudity | None |
| Graphic Sexual Content and Nudity | None |
| Contests / Gambling | No |
| Unrestricted Web Access | No *(no embedded browser; saved booking URLs open externally in Safari)* |
| **Resulting Rating** | **4+** |

---

## 6. China Mainland (`CHN`) App Compliance Checklist (ASC Web Portal — `v1.0.1`)

> These fields are configured in the App Store Connect Web Portal (not exposed via public ASC REST API) before enabling territory `CHN`:

- **MIIT App ICP Filing Number (工信部 App 备案号)**: Enter approved individual App ICP number (e.g., `京ICP备XXXXXXXX号-XA`).
- **App Name Exact Match**: `zh-Hans` App Name in ASC is **`途票夹`**, matching the MIIT-filed individual App ICP Chinese App Name character-for-character (`en-US` remains `Passline - Travel Pass Wallet`).
- **AIGC / Generative AI Compliance**: **No** *(No generative AI service is operated or provided in China Mainland; optional third-party BYOK cloud AI is disabled at both UI and network layers on `CHN`, leaving only offline Vision OCR, local heuristics, and Apple's on-device `FoundationModels`.)*
- **Internet Information Services / Public Opinion Security Assessment**: **No** *(No accounts, no backend, no public UGC/messaging; iCloud sync uses Apple's Private CloudKit database routed automatically via GCBD in China Mainland.)*
- **China Mainland Maps Handoff**: `CHN` storefront replaces Google Maps with Apple Maps + Amap (高德地图).
- **Privacy Policy & Support URLs**: Hosted on the developer's ICP-filed China Mainland custom HTTPS domain so reviewers and users in China Mainland load pages reliably without `github.io` timeouts.
