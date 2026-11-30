# 体检档案

给自己看的体检 / 化验 / 影像报告夹。原生 SwiftUI，iPhone、iPad 和 Mac 共用一套代码。原件和指标写在当前 Apple ID 的 **iCloud 私有数据库**里，文字识别在这台设备上完成，不会把报告送到医院接口、公共 CloudKit 库或任何外部模型。

仓库里只有虚构演示数据（临江市第一人民医院体检中心、青禾健康体检中心，受检者写的是「演示档案」）。不要放真实病历。

代码仓库：[github.com/cbatbj/folio](https://github.com/cbatbj/folio)。

## 下载 Mac 测试包

推到 `main` 之后，GitHub Actions 会在 macOS 上编一个**未签名**的 `ExamArchive.app`，并打成 zip。不需要 Apple Developer Program、Developer ID、公证或 TestFlight。这个流程不提供可安装的 iPhone 包。

1. 打开 [Actions](https://github.com/cbatbj/folio/actions/workflows/mac-test-build.yml)，进入最新一次成功的 **Mac test build**。页面底部的 Artifact 名为 **ExamArchive-macOS**，下载后解压得到 `ExamArchive.app`。
2. 同一次运行也会发一个预发布版本，标签类似 `mac-` 加提交前 7 位。在 [Releases](https://github.com/cbatbj/folio/releases) 里下载 `ExamArchive-macOS.zip` 即可，不必进 Actions。

若 macOS 提示「无法验证开发者」或「已损坏」：在访达里按住 **Control** 点按 `ExamArchive.app`，选择 **打开**，再确认一次。

这个测试包没有开发者 Team ID，iCloud 权限不会被系统承认。它**不会打开 CloudKit**，档案直接写在本机备用库，设置页会写明原因。同步到私有库需要用 Xcode 按下面的步骤签名，并在系统设置里登录 Apple ID。

## 用 Xcode 打开

需要 macOS 上的 **Xcode 16 或更新版本**（iOS 17 / macOS 14 SDK）。

1. 打开 `ExamArchive.xcodeproj`。
2. 运行 iPhone / iPad：scheme 选 **ExamArchive**，目的地选模拟器或真机。
3. 运行 Mac：scheme 选 **ExamArchive-Mac**。
4. 解析和趋势的单元测试在 Mac scheme 里按 **⌘U**。

界面是中文。第一次启动会把应用语言设为简体中文，方便系统文件选择器和日期显示也用中文。

## Bundle ID 和签名

| 目标 | Bundle ID |
| --- | --- |
| ExamArchive（iOS / iPad） | `app.examarchive.ExamArchive` |
| ExamArchiveMac | `app.examarchive.ExamArchive` |
| ShareExtension | `app.examarchive.ExamArchive.ShareExtension` |
| ExamArchiveTests | `app.examarchive.ExamArchiveTests` |

iOS 和 Mac 用同一个 Bundle ID，这样它们可以共用一个 CloudKit 容器。如果这个 ID 已经被别的开发者占用，三个应用目标一起改，并同步改下面的容器和 App Group。

签名步骤：

1. 选中 **ExamArchive**、**ExamArchiveMac**、**ShareExtension**。
2. Signing & Capabilities 里选你的 **Team**。三个目标用同一个 Team。
3. Signing 保持 Automatically manage signing。

模拟器可以在选好 Team 之后本地签名运行。真机需要这个 Team 的开发证书。

## 打开 iCloud 和 CloudKit

应用只使用 **私有数据库**。代码里是：

`ModelConfiguration(cloudKitDatabase: .private("iCloud.app.examarchive.ExamArchive"))`

不要改成 public database，也不要再加一套自己的服务器。

在 Xcode 里为 **ExamArchive** 和 **ExamArchiveMac** 确认这些能力（entitlements 里已经写好，签名时 Xcode 会按它们向开发者门户登记）：

1. **iCloud**
2. 勾选 **CloudKit**
3. 容器：`iCloud.app.examarchive.ExamArchive`
4. **App Groups**：`group.app.examarchive.shared`  
   iOS 应用、Mac 应用、**ShareExtension** 都要有同一个组。分享扩展只靠它把 PDF / 照片交给主应用，不自己打开数据库。

容器 ID 也写在 `ExamArchive/App/AppIdentity.swift`。改 Bundle ID 时，一起改：

- `AppIdentity.swift` 里的 `cloudKitContainerID` 和 `appGroupID`
- `ExamArchive/ExamArchive-iOS.entitlements`
- `ExamArchive/ExamArchive-macOS.entitlements`
- `ShareExtension/ShareExtension.entitlements`
- `ShareExtension/ShareViewController.swift` 里的 `appGroupID`

可选：如果希望应用在后台也能收到 CloudKit 静默推送，再给 iOS 目标打开 **Push Notifications**，并在 Info 里加上 `remote-notification` 后台模式。不打开也能在应用运行时同步。

第一次用开发签名成功连上 iCloud 后，CloudKit Console 的 **Development** 环境会出现 SwiftData 生成的记录类型（底层是 `NSPersistentCloudKitContainer`）。那是私有库的 schema，不是公共库。上架前才需要把 Development schema 部署到 Production；这个工程不做上架。

## 登录 Apple ID 才会真正同步

CloudKit 同步需要设备或模拟器登录一个真实 Apple ID：

- iPhone：设置 → 顶部 Apple ID → 打开 iCloud
- Mac：系统设置 → Apple ID → iCloud
- 模拟器：同样打开设置应用登录

没登录、未签名，或 Xcode 里还没勾上 iCloud 时，应用不应崩溃：

- 进程有开发者 Team ID，并且签名里包含 CloudKit 容器：数据写在 CloudKit 支持的本地库里，登录后会同步到私有库。
- 未签名、ad-hoc 或 Team ID 为空：不创建 CloudKit 容器，直接用本机备用库。设置页会写明原因。之后用带 Team 的签名重新运行、私有库可用时，会按每份档案的 ID 把备用库搬过去，搬成功才删备用库。
- 连本地库也建不了：只放在内存里，离开应用就没了，设置页会说明。

可以先导入、手填指标、看趋势，再去登录。

## 隐私说明和用途字符串

`ExamArchive/Info-iOS.plist` 与 `ExamArchive/Info-macOS.plist`：

- **NSCameraUsageDescription**：拍摄纸质报告（仅 iPhone 有相机入口）
- **NSPhotoLibraryUsageDescription**：从相册选照片
- 文档类型登记了 PDF 和图片，所以访达 / 文件 App 里可以用「打开方式」交给体检档案
- `ITSAppUsesNonExemptEncryption` 为 false（只用系统加密和本机校验，没有自备加密协议）

`ExamArchive/PrivacyInfo.xcprivacy` 声明：不追踪、不采集，访问了 UserDefaults（`CA92.1`，只给本应用保存语言和一次迁移提示）和文件时间戳（`C617.1`，应用自己的目录）。分享扩展有一份自己的隐私清单。

报告原文用 SwiftData 的外部存储放进私有库，列表里只放缩略图。

## 这个版本能做什么

- 从文件、相册、拖放、Mac 的「文件 → 导入报告…」（⌘N）、iPhone 相机，以及 iOS 分享面板导入 PDF 或照片。
- 分享扩展把文件放进 App Group 收件箱。回到应用后，档案页会出现「待整理」，再核对。
- 本机 Vision 识别（数字 PDF 先读文字层）。中文化验单经常认错，导入后要核对项目、结果、单位和参考区间；可以取消勾选、改字，或从常见项目里补。
- 档案按日期列出，可按血液、生化、影像、尿液、综合、其他，以及「超出参考」筛选，也能搜索名称、医院和指标。
- 详情里看原件，添加或修改指标（名称、结果、单位、参考区间、日期）。
- 趋势页把同名指标画在一起（`WBC` 和「白细胞计数」算同一个）。超出**该次自己的**参考区间的点会标成偏高或偏低。单位不一致时只提示，不换算。连线不是两次检查之间的测量值。
- 设置页看 iCloud 状态、容器 ID，载入或删掉演示数据。

参考区间按闭区间。只写了上限（例如 `<5.2`）或下限时，另一侧不设限。没有数值或没有区间时，不标超范围。

## 演示数据

档案为空时，或在设置里，可以载入 6 份虚构报告：三次血常规、两次生化、一次胸部 CT。其中 2025 年 8 月的血常规和 2026 年 1 月的生化有超出参考的项目，用来看趋势。重新载入会换掉演示，不会动你自己导入的档案。
