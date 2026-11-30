import Foundation
#if os(macOS)
import Security
#endif

/// 签名、容器和 App Group 要和 entitlements、Xcode 能力面板里的值一致。
enum AppIdentity {
    static let displayName = "体检档案"
    static let bundleID = "app.examarchive.ExamArchive"
    static let cloudKitContainerID = "iCloud.app.examarchive.ExamArchive"
    static let appGroupID = "group.app.examarchive.shared"
    static let maxFileBytes = 80 * 1024 * 1024
    static let localStoreReason = "没有可用的开发者签名：Team ID 为空，或签名里没有 iCloud 容器 \(cloudKitContainerID) 的 CloudKit 权限。未签名和临时签名的包不会打开 CloudKit，档案保存在本机备用库。用 Xcode 选择 Team，打开 iCloud 与 CloudKit 后重新运行，才会写入私有库。"

    static var isRunningTests: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["XCTestConfigurationFilePath"] != nil { return true }
        return ProcessInfo.processInfo.arguments.contains { $0.contains("xctest") }
    }

    /// 只有带真实 Team ID、并且签名里真有 CloudKit 容器权限时才打开私有库。
    /// 未签名、ad-hoc、空 Team 的进程在这里直接返回 false，避免 NSCloudKitMirroringDelegate 启动后中止进程。
    static var canUsePrivateCloudKit: Bool {
        #if EXAMARCHIVE_UNSIGNED
        return false
        #else
        #if os(macOS)
        // Mac 上以代码签名为准。读不到 Team ID（未签名、ad-hoc、或签名信息打不开）就不要打开 CloudKit。
        guard let signature = CodeSignature.read() else { return false }
        return CloudKitSigning.allowsPrivateContainer(
            teamID: signature.teamID,
            entitlements: signature.entitlements,
            containerID: cloudKitContainerID
        )
        #else
        return CloudKitSigning.allowsPrivateContainer(
            teamID: ProvisioningProfile.teamID,
            entitlements: ProvisioningProfile.entitlements,
            containerID: cloudKitContainerID
        )
        #endif
        #endif
    }
}

enum CloudKitSigning {
    static func allowsPrivateContainer(teamID: String?, entitlements: [String: Any], containerID: String) -> Bool {
        let team = teamID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !team.isEmpty else { return false }
        let containers = strings(entitlements["com.apple.developer.icloud-container-identifiers"])
        let services = strings(entitlements["com.apple.developer.icloud-services"])
        return containers.contains(containerID) && services.contains("CloudKit")
    }

    static func strings(_ value: Any?) -> [String] {
        switch value {
        case let text as String:
            return [text]
        case let list as [String]:
            return list
        case let list as [Any]:
            return list.compactMap { $0 as? String }
        default:
            return []
        }
    }
}

private struct SignatureFacts {
    var teamID: String?
    var entitlements: [String: Any]
}

private enum CodeSignature {
    static func read() -> SignatureFacts? {
        #if os(macOS)
        guard let executable = Bundle.main.executableURL else { return nil }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(executable as CFURL, [], &code) == errSecSuccess, let code else {
            return nil
        }
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &information) == errSecSuccess,
              let information = information as? [String: Any] else {
            return nil
        }
        let team = information[kSecCodeInfoTeamIdentifier as String] as? String
            ?? information["teamid"] as? String
        let entitlements = information[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
            ?? information["entitlements-dict"] as? [String: Any]
            ?? [:]
        return SignatureFacts(teamID: team, entitlements: entitlements)
        #else
        return nil
        #endif
    }
}

#if !os(macOS)
private enum ProvisioningProfile {
    static var teamID: String? {
        let teams = plist?["TeamIdentifier"] as? [String]
        if let team = teams?.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return team
        }
        return entitlements["com.apple.developer.team-identifier"] as? String
    }

    static var entitlements: [String: Any] {
        plist?["Entitlements"] as? [String: Any] ?? [:]
    }

    private static var plist: [String: Any]? {
        let url = Bundle.main.bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8)),
              start.lowerBound < end.upperBound else { return nil }
        let xml = data[start.lowerBound..<end.upperBound]
        return try? PropertyListSerialization.propertyList(from: Data(xml), options: [], format: nil) as? [String: Any]
    }
}
#endif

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
