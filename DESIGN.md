# Passline — 产品与技术架构设计文档

> **一句话定位**：极轻量、离线优先的 iOS 旅行票据时间轴夹子。零负担收纳散落在邮件、PDF、截图、Apple Wallet 中的门票、温泉券、车票与酒店单，按票面时间自动串联，检票口一秒亮码。

---

## 1. 产品定位与核心原则

- **不做重型行程规划**：不需要填写交通接驳、路线图或攻略；所有交互围绕「3 秒存进去、1 秒亮出码」。
- **单一统一票夹（Single Source of Truth）**：PDF、截图、`.pkpass`、网页链接、纯文字酒店确认单全部收口到 Passline 统一时间轴；直接解析 `.pkpass` 原文件（并支持转发给系统 Apple Wallet），不反向生成需付费 Pass 证书签名的 `.pkpass`。
- **100% 离线优先**：所有原件（PDF/截图/文本）与矢量条码数据本地持久化，出国无网/信号差时秒开亮码。
- **隐私优先、零后端服务器**：无自有服务器、无邮箱 OAuth 授权；个人同步走 Apple iCloud（CloudKit 私有库），默认 AI 解析走免费端侧 Apple `FoundationModels`，可选自带 API Key 直连模型厂商。

---

## 2. 平台、环境与工程架构

### 2.1 目标平台与开发环境
- **开发工具**：Xcode 27+（iOS 27 SDK）
- **目标设备**：iPhone 优先（单手操作体验拉满），SwiftUI 自适应布局原生兼容 iPad 及 Apple Silicon Mac（出发前可在 Mac 上直接拖入邮件 PDF，通过 iCloud 自动同步到手机）
- **部署系统版本**：iOS 26.0+（在 iOS 27+ 设备上自动启用 `FoundationModels` 原生多模态 `Attachment(image)`，iOS 26 设备自动回退至 Vision OCR + 端侧文本 `@Generable`）
- **签名与 Capabilities**（付费 Apple Developer 账号）：
  - `App Groups`（如 `group.<team>.passline`）：主 App、Share Extension、Widget/Live Activity 共享本地 SwiftData 存储与缓存
  - `iCloud`（`CloudKit` Private Database）：个人多设备自动同步
  - `Keychain Sharing`：安全存储可选的 BYOK 云端 AI API Key

### 2.2 模块划分（Targets & Local Swift Package）

```text
Passline.xcodeproj
├── PasslineCore (Local Swift Package — 全 Target 共享)
│   ├── Models/               # SwiftData 模型（CloudKit 兼容）
│   ├── Timeline/             # 票面时间与目的地时区排序引擎
│   ├── Extraction/           # Vision 条码/OCR、PDFKit 渲染、.pkpass 解析
│   ├── AI/                   # 三层解析调度器（iOS 27 多模态 / iOS 26 文本 / BYOK 云端）
│   ├── Barcode/              # 高清矢量条码生成与裁剪兜底
│   ├── Transfer/             # .travelpack 导出与导入（同行人分享）
│   └── Storage/              # App Group 容器配置与 Keychain 封装
├── Passline (Main App Target)
│   ├── Features/
│   │   ├── Trips/            # 旅程列表、当前旅程直达、待整理收件箱
│   │   ├── Timeline/         # 按日时间轴、酒店置顶挂靠、顶部通票区
│   │   ├── VoucherDetail/    # 全屏亮码（自动提亮）、多码滑动、原件预览
│   │   ├── Import/           # 相册/文件/剪贴板/扫码导入 & 3秒确认微调页
│   │   └── Settings/         # AI 引擎设置、BYOK Key 配置、iCloud 状态
│   └── DesignSystem/         # Flighty/Wallet 风格主题、色标、卡片组件
├── PasslineShareExtension    # iOS 系统共享菜单（收 PDF/图片/.pkpass/URL/文本）
└── PasslineWidgets           # Home/Lock Screen Widget + Live Activities（灵动岛）
```

---

## 3. 数据模型（SwiftData + CloudKit 兼容设计）

为保证 SwiftData + CloudKit 私有库自动同步零报错，所有模型遵循 CloudKit 规范：
- 不使用 `@Attribute(.unique)`；
- 所有属性提供默认值或设为可选；
- 所有关系声明为可选数组并显式配置 `inverse`。

### 3.1 `Trip`（旅程）
| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 唯一标识 |
| `name` | `String` | 如「2026 关西温泉行」 |
| `destinationName` | `String` | 如「大阪 / 京都」 |
| `timeZoneIdentifier` | `String` | 目的地 IANA 时区，如 `"Asia/Tokyo"` |
| `startDateString` | `String?` | 票面日期 `"YYYY-MM-DD"`（可自动按内部票据推算） |
| `endDateString` | `String?` | 票面日期 `"YYYY-MM-DD"` |
| `accentColorKey` | `String` | 旅程主题色标识 |
| `isArchived` | `Bool` | 结束后归档 |
| `vouchers` | `[Voucher]?` | 归属该旅程的票据（`trip == nil` 即归入「待整理」收件箱） |

### 3.2 `Voucher`（核心票据卡片）
| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 唯一标识 |
| `trip` | `Trip?` | 所属旅程，`nil` 表示在「待整理收件箱」 |
| `categoryRaw` | `String` | 类别：`ticket`（门票）、`onsen`（温泉/体验）、`transport`（交通/车票）、`hotel`（酒店）、`dining`（餐饮）、`other`（其他） |
| `title` | `String` | 票据主标题（如「岚山温泉 露天风吕预约」） |
| `subtitle` | `String` | 副标题/补充（如「含晚餐 · 2位成人」） |
| `providerName` | `String` | 平台或发行方（如 Klook / JR West / Booking） |
| `timeModeRaw` | `String` | 时间形态：`exact` / `singleDay` / `multiDaySpan` / `flexiblePass` |
| `startDateString` | `String?` | 票面开始日期 `"YYYY-MM-DD"`（Wall-Clock，不随系统时区偏移） |
| `startTimeString` | `String?` | 票面开始时间 `"HH:mm"`（如 `"14:00"`） |
| `endDateString` | `String?` | 票面结束日期 `"YYYY-MM-DD"`（酒店退房日/通票截止日） |
| `endTimeString` | `String?` | 票面结束时间 `"HH:mm"`（如车票到达或退房 `"11:00"`） |
| `timeZoneOverrideIdentifier` | `String?` | 单张票据独立时区覆盖（跨时区航班/跨境列车场景） |
| `confirmationCode` | `String` | 预约号 / 订单号（一键复制；无条码时大字号居中展示） |
| `accessPin` | `String` | 门禁密码 / 自助入住码 / 核销 PIN（一键复制） |
| `seatOrRoomInfo` | `String` | 座位号 / 车厢 / 房型 |
| `locationName` | `String` | 地点名称 |
| `address` | `String` | 详细地址（支持一键拉起 Apple / Google Maps） |
| `latitude` / `longitude` | `Double?` | 可选坐标（`.pkpass` 或地图解析附带） |
| `sourceURL` | `String` | 预约网页链接（如有） |
| `notes` | `String` | 备注 / 检票须知（如「提前 15 分钟在 2 号窗口换票」） |
| `isUsed` | `Bool` | 用户手动标记已使用 |
| `usedAt` | `Date?` | 核销时间 |
| `barcodes` | `[VoucherBarcode]?` | 一张卡片挂载多个条码（多人同行 / 套票） |
| `attachments` | `[VoucherAttachment]?` | 原始附件（PDF / 截图 / `.pkpass` / 原始文本） |

### 3.3 `VoucherBarcode`（一卡多码）
| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 唯一标识 |
| `sortOrder` | `Int` | 滑动展示顺序 |
| `label` | `String` | 标签（如「成人 1」「成人 2」「入场码」「餐券码」） |
| `payload` | `String` | 原始条码内容字符串 |
| `symbologyRaw` | `String` | `qr` / `aztec` / `pdf417` / `code128` / `ean13` / `dataMatrix` / `imageCrop` |
| `croppedImageData` | `Data?` | `@Attribute(.externalStorage)`，当条码为特殊格式无法矢量重绘时直接存高清裁剪图 |
| `isUsed` | `Bool` | 支持单码单独打勾（比如套票里先用了入场码，餐券码还没用） |

### 3.4 `VoucherAttachment`（原件留存）
| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 唯一标识 |
| `sortOrder` | `Int` | 排序 |
| `kindRaw` | `String` | `pdf` / `image` / `pkpass` / `rawText` |
| `originalFilename` | `String` | 原文件名 |
| `fileData` | `Data?` | `@Attribute(.externalStorage)`，离线本地存储并随 SwiftData + CloudKit 自动同步 |
| `rawText` | `String` | 纯文字邮件内容或提取后的 OCR 文本 |

---

## 4. 时间轴与时区引擎设计

### 4.1 票面时间优先（Wall-Clock Time）
- 无论用户身处北京（UTC+8）整理行前票据，还是落地东京（UTC+9）/ 巴黎（UTC+1），UI 上永远原样显示票面时间（如 `5月2日 14:00`），绝不做时区换算导致看错时间。
- 仅在判断 **「今天 / 还有多久开始 / 已过期 / 下一张票」** 时，以有效目的地时区（`voucher.timeZoneOverrideIdentifier ?? trip.timeZoneIdentifier`）构造 `Date` 与当前系统时间对比。

### 4.2 旅程内分区布局
1. **顶部「随时可用 / 通票区」**：收纳 `timeMode == .flexiblePass` 的票据（如 3 日周游券、无指定日期的景点通票、优惠券），折叠/横向胶囊条展示，不打乱每日流水。
2. **按日时间轴（Day 1, Day 2, ...）**：
   - **住宿置顶挂靠条**：若某天落在酒店单的 `[startDate, endDate]` 区间内，当天顶部以细条挂靠当前入住酒店（点击直接看地址、确认号、门禁密码，不必翻回入住第一天）；完整酒店卡片同时出现在入住当天。
   - **当日全天有效票**（`singleDay`）：排在该日精确时刻之前，标注「全天有效」。
   - **精确时刻票**（`exact`）：按 `startTimeString` 升序排列，左侧串联柔和时间轴线。
3. **状态自动沉底**：`isUsed == true` 或目的地时间已超过结束时间（无结束时间则默认开始后 3 小时）的票据自动弱化透明度，并可一键折叠至「已使用/已过期」区域。

---

## 5. 三层解析流水线与导入架构

### 5.1 全格式统一入口
- **App 内导入**：照片图库（PhotosPicker）、文件（PDF / `.pkpass`）、剪贴板一键识别、实时扫码、macOS/iPad 拖拽（`.onDrop`）。
- **iOS Share Extension**：接收 `com.adobe.pdf`、`public.image`、`com.apple.pkpass`、`public.url`、`public.plain-text`。
  - Share Extension 内仅做轻量快速保存（拷贝原件 + 本地 Vision 秒抠二维码 + 快速填基础标题/归属旅程或丢进「待整理」），确保在严格内存限制（~120MB）下绝不 OOM；复杂 AI 解析在主 App 打开或后台继续完成。

### 5.2 三层解析策略（离线优先 + 免费端侧优先）

```text
原始输入 (PDF / Image / .pkpass / URL / Text)
   │
   ├─► [Layer 1: 100% 离线确定性提取（必跑）]
   │     ├── .pkpass  → 直接解压 pass.json，精准提取条码、时间、地点、机构名（零 AI 成本）
   │     ├── PDF      → PDFKit 逐页提取文本 + 渲染关键页图片 + Vision 逐页抠取全部条码
   │     ├── Image    → Vision 抠取全部条码（支持一图多码）+ VNRecognizeTextRequest 多语种 OCR
   │     └── Text/URL → 保留原文 + NSDataDetector 提取日期/地址/链接兜底
   │
   ├─► [Layer 2: 默认免费端侧 AI（Apple FoundationModels）]
   │     ├── 检测 SystemLanguageModel.default.availability
   │     ├── iOS 27+ → LanguageModelSession + Attachment(image) 多模态识图 + @Generable 输出 ParsedVoucherDraft
   │     └── iOS 26  → LanguageModelSession + OCR/PDF 截断摘要文本 + @Generable 输出 ParsedVoucherDraft
   │
   └─► [Layer 3: 可选 BYOK 云端 AI 增强/兜底（设置中自主开启）]
         ├── 协议支持：OpenAI 兼容（自定义 Base URL / Key / Model）+ Google Gemini 原生协议
         ├── 默认发压缩图（长边 ≤ 1536px）+ 文本；设置提供「仅发送本地 OCR 文本」隐私开关
         ├── 适用场景：端侧模型不可用（如国行未开 Apple Intelligence / 老机型），或在确认页点击「用云端重识别」处理极复杂多语种票据
         └── 无网 / 未配 Key 时直接以 Layer 1 结果进入「3 秒快速微调页」
```

### 5.3 3 秒导入确认页（Human-in-the-Loop）
任何解析结果均不静默覆盖用户意图：导入后弹出极简确认 Sheet，高亮预填好的「标题、类别、日期时间、确认号、已识别条码数、归属旅程」，用户扫一眼点「保存」即可完成；也可一键切换「用云端重识别」或编辑每个条码的标签（如「成人 1 / 成人 2」）。

---

## 6. 检票口现场体验、小组件与同行人分享

### 6.1 全屏亮码体验
- **自动亮度与防息屏**：打开全屏亮码 Sheet 时记录当前 `UIScreen.brightness` 并拉升至 `1.0`，同时开启 `isIdleTimerDisabled = true`；退出页面或 App 切后台时立即恢复原亮度与休眠策略。
- **纯白高对比度码区**：即使系统处于深色模式，二维码/条形码画布始终保持纯白底 + 留白静区（Quiet Zone），确保景区/闸机老旧扫码枪一次扫过。
- **一卡多码连扫**：底部页码指示器 + 左右滑动切换多个条码，支持单个码轻点标记「已扫」。
- **无码降级展示**：若凭证无条码（如纯文字酒店确认单），码区自动切换为超大字号等宽字体展示 **确认号 / 门禁密码** + 一键复制按钮。
- **原件一键切换**：码区下方一键拉出原始 PDF（支持缩放翻页）或原截图；若来源为 `.pkpass`，提供「添加到 Apple Wallet」按钮交给系统 `PKAddPassesViewController`。

### 6.2 快捷现场操作
- 确认号、门禁密码一键复制 + 轻触觉反馈提示。
- 地址一键跳转导航：检测手机是否安装 Google Maps，提供 Apple Maps / Google Maps 快速拉起。

### 6.3 桌面 / 锁屏 Widget 与灵动岛（Live Activities）
- **WidgetKit**：通过 App Group 读取共享 SwiftData 数据库，按目的地当前时间自动选出「下一张即将使用的票」，支持锁屏小组件与桌面小/中号组件；点击通过 Deep Link（`passline://voucher/<id>?present=code`）直达该票的全屏亮码页。
- **ActivityKit（灵动岛 / 锁屏实时活动）**：
  - 零推送服务器实现：每张票据详情页提供一键 **「固定到灵动岛 / 锁屏」** 开关，同时在用户打开 App 时若检测到 2 小时内有即将入场的精确时刻票据，自动提示或启动 Live Activity；
  - 灵动岛紧凑态显示票种图标 + 倒计时/时刻，展开态显示标题、入场时间、确认号/座位与「亮码」直达入口。

### 6.4 同行人分享（`.travelpack`）
- 注册自定义文档类型 `com.passline.travelpack`（本质为标准 ZIP 归档，内含 `manifest.json` 与 `attachments/` 二进制附件）。
- 支持导出 **单张票据** 或 **整趟旅程**，直接通过 AirDrop / 微信 / 系统分享发给旅伴；旅伴点击 `.travelpack` 直接在 Passline 打开导入，按 `UUID` 自动去重更新，全程零服务器。

---

## 7. 视觉设计规范

- **风格定位**：现代苹果原生工具风（参考 Flighty 与 Apple Wallet），强调信息层级、留白呼吸感与低视觉噪音。
- **分类色标体系（柔和语义色，适配浅/深色模式）**：
  - 景点门票（`ticket`）：翡翠绿
  - 温泉 / 体验（`onsen`）：暖琥珀橙
  - 车票 / 交通（`transport`）：晴空蓝
  - 酒店住宿（`hotel`）：靛蓝紫
  - 餐饮 / 预约（`dining`）：珊瑚粉
  - 其他（`other`）：中性板岩灰
- **排版**：时间与确认号使用等宽数字（`.monospacedDigit()` / `.monospaced`），防止对齐抖动与数字混淆（如 `0/O`、`1/I`）。

---

## 8. 开发里程碑规划（Xcode 27 就绪后按序推进）

1. **Milestone 1 — 工程骨架与数据层**：创建 Xcode 工程与 `PasslineCore`、SwiftData + CloudKit Schema、App Group 容器、时间轴与时区引擎单元测试。
2. **Milestone 2 — 旅程时间轴与全屏亮码 UI**：完成旅程页、按日时间轴、酒店置顶挂靠、通票区、全屏提亮多码展示、原件查看、一键复制与地图导航。
3. **Milestone 3 — 全格式提取与三层 AI 解析**：实现 Vision 抠码/OCR、PDFKit 渲染、`.pkpass` 解析、iOS 27 `FoundationModels` 多模态 `@Generable`、BYOK OpenAI/Gemini 客户端与 3 秒确认页。
4. **Milestone 4 — 系统生态集成**：接入 `PasslineShareExtension`、锁屏/桌面 Widget、灵动岛 Live Activities、`.travelpack` 导出/导入与 iCloud 真机同步验证。
