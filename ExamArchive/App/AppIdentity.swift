import Foundation

/// 签名、容器和 App Group 要和 entitlements、Xcode 能力面板里的值一致。
enum AppIdentity {
    static let displayName = "体检档案"
    static let bundleID = "app.examarchive.ExamArchive"
    static let cloudKitContainerID = "iCloud.app.examarchive.ExamArchive"
    static let appGroupID = "group.app.examarchive.shared"
    static let maxFileBytes = 80 * 1024 * 1024

    static var isRunningTests: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["XCTestConfigurationFilePath"] != nil { return true }
        return ProcessInfo.processInfo.arguments.contains { $0.contains("xctest") }
    }
}

enum RuntimeStoreMode: Equatable {
    case cloudKit
    case local(reason: String)
    case memory(reason: String)

    var title: String {
        switch self {
        case .cloudKit: "iCloud 私有数据库"
        case .local: "本机备用库"
        case .memory: "临时内存"
        }
    }

    var persists: Bool {
        if case .memory = self { return false }
        return true
    }
}
