import CloudKit
import Foundation
import Observation

@MainActor
@Observable
final class CloudStatusMonitor {
    let storeMode: RuntimeStoreMode
    var accountStatus: CKAccountStatus = .couldNotDetermine
    var detail = "正在检查 iCloud…"
    var checkedAt: Date?
    private(set) var lastError: String?

    init(storeMode: RuntimeStoreMode) {
        self.storeMode = storeMode
        if case .cloudKit = storeMode, AppIdentity.canUsePrivateCloudKit {
            detail = "正在检查 iCloud…"
        } else {
            accountStatus = .couldNotDetermine
            detail = "未连接 CloudKit。档案保存在这台设备上。"
        }
    }

    func refresh() async {
        if AppIdentity.isRunningTests {
            detail = "单元测试不连接 iCloud。"
            checkedAt = Date()
            return
        }
        guard case .cloudKit = storeMode, AppIdentity.canUsePrivateCloudKit else {
            accountStatus = .couldNotDetermine
            lastError = nil
            detail = "这个安装包没有可用的开发者签名，因此不会连接 CloudKit，也不会启动 iCloud 镜像。档案保存在本机。要写入私有库，请在 Xcode 里选择 Team，打开 iCloud 与 CloudKit，容器使用 \(AppIdentity.cloudKitContainerID)，再用已登录的 Apple ID 运行。"
            checkedAt = Date()
            return
        }
        let container = CKContainer(identifier: AppIdentity.cloudKitContainerID)
        do {
            let status = try await container.accountStatus()
            accountStatus = status
            lastError = nil
            detail = Self.message(for: status)
        } catch {
            accountStatus = .couldNotDetermine
            lastError = error.localizedDescription
            detail = "还不能确认 iCloud。请在 Xcode 打开 iCloud 与 CloudKit，容器使用 \(AppIdentity.cloudKitContainerID)，再用已登录的 Apple ID 运行。"
        }
        checkedAt = Date()
    }

    var accountTitle: String {
        switch accountStatus {
        case .available: "已登录 iCloud"
        case .noAccount: "未登录 iCloud"
        case .restricted: "iCloud 受限"
        case .couldNotDetermine: "状态未知"
        case .temporarilyUnavailable: "iCloud 暂时不可用"
        @unknown default: "状态未知"
        }
    }

    static func message(for status: CKAccountStatus) -> String {
        switch status {
        case .available:
            return "已登录 iCloud。档案写入这个 Apple ID 的私有数据库，不会进入公共库，也不会发到其他服务器。"
        case .noAccount:
            return "这台设备还没有 iCloud。可以先在本机导入和查看。登录 Apple ID 后，签名正确的安装包会把档案同步到私有库。"
        case .restricted:
            return "iCloud 受到限制，例如家长控制或设备管理。本机建档仍然可用。"
        case .couldNotDetermine:
            return "暂时无法确定 iCloud 状态。本机建档不受影响，可以稍后再查。"
        case .temporarilyUnavailable:
            return "iCloud 暂时不可用。档案先留在这台设备上，恢复后会再尝试同步。"
        @unknown default:
            return "遇到未列出的 iCloud 状态。本机建档仍然可用。"
        }
    }

    var signInHint: String {
        #if os(iOS)
        "打开 iPhone 的「设置」，点顶部登录 Apple ID，并确认 iCloud 已打开。"
        #else
        "打开 Mac 的「系统设置」，登录 Apple ID，并确认 iCloud 已打开。"
        #endif
    }
}
