import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(CloudStatusMonitor.self) private var cloud
    @Environment(ImportCoordinator.self) private var importer
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExamReport.examDate, order: .reverse) private var reports: [ExamReport]
    @AppStorage(ArchiveStore.migrationFlag) private var showMigration = false
    @State private var confirmDeleteAll = false
    @State private var confirmSamples = false
    @State private var copied = false
    @State private var errorText: String?

    private var sampleCount: Int { reports.filter(\.isSample).count }

    var body: some View {
        page
        .confirmationDialog("载入演示档案？", isPresented: $confirmSamples, titleVisibility: .visible) {
            Button("载入") { loadSamples() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会放入 6 份虚构报告，方便看超出参考区间的趋势。已有演示会被换掉。")
        }
        .confirmationDialog("删除全部档案？", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("全部删除", role: .destructive) { deleteAll() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这个动作不能在应用里撤销。")
        }
        .alert("没能完成", isPresented: Binding(
            get: { errorText != nil },
            set: { if !$0 { errorText = nil } }
        )) {
            Button("好") { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
        .task {
            if cloud.checkedAt == nil {
                await cloud.refresh()
            }
        }
    }

    @ViewBuilder
    private var page: some View {
        #if os(macOS)
        macPage
        #else
        iosPage
        #endif
    }

    private var macPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("设置")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text("同步、容器和这台设备上的档案。")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.bottom, 4)

                settingsCard("同步") {
                    settingRow("存储", cloud.storeMode.title)
                    settingRow("iCloud", cloud.accountTitle)
                    Text(cloud.detail)
                        .font(.callout)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if cloud.accountStatus == .noAccount {
                        Text(cloud.signInHint)
                            .font(.callout)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let checked = cloud.checkedAt {
                        Text("检查于 \(Formatters.day(checked))")
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                    }
                    Button("重新检查 iCloud") {
                        Task { await cloud.refresh() }
                    }
                    .buttonStyle(.bordered)
                    if showMigration {
                        Text("已把本机备用库里的档案搬进 iCloud 私有库。")
                            .font(.callout)
                        Button("知道了") { showMigration = false }
                    }
                    note("档案在当前 Apple ID 的私有数据库里。没有公共库，也不会把报告送到医院接口或其他服务器。文字识别在这台设备上完成。")
                }

                if case .local(let reason) = cloud.storeMode {
                    settingsCard("为什么还没进 iCloud") {
                        Text("用 Xcode 选择 Team，打开 iCloud 并勾选 CloudKit，容器使用下面的 ID，然后重新运行。未登录时仍然可以建档。未签名的测试包不会打开 CloudKit，档案留在本机备用库。")
                            .font(.callout)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        DisclosureGroup("系统说明") {
                            Text(reason)
                                .font(.footnote)
                                .foregroundStyle(Theme.muted)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else if case .memory(let reason) = cloud.storeMode {
                    settingsCard("临时内存") {
                        Text("现在的档案在离开应用后会消失。\(reason)")
                            .font(.callout)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                settingsCard("容器") {
                    Text(AppIdentity.cloudKitContainerID)
                        .font(.footnote.monospaced())
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(copied ? "已拷贝" : "拷贝容器 ID") {
                        PlatformImage.copy(AppIdentity.cloudKitContainerID)
                        copied = true
                    }
                    .buttonStyle(.bordered)
                    settingRow("App Group", SharedInbox.isAppGroupAvailable ? "可用" : "未启用")
                    note("分享扩展要把文件先放进 \(AppIdentity.appGroupID)。主应用、Mac 目标和分享扩展都要勾选同一个 App Group。")
                }

                settingsCard("演示") {
                    settingRow("可见档案", "\(reports.count) 份")
                    settingRow("其中演示", "\(sampleCount) 份")
                    HStack(spacing: 10) {
                        Button("载入演示数据") { confirmSamples = true }
                            .buttonStyle(.borderedProminent)
                        if sampleCount > 0 {
                            Button("移除演示数据", role: .destructive) { removeSamples() }
                                .buttonStyle(.bordered)
                        }
                    }
                    note("演示档案是虚构的医院和体检中心，受检者写的是「演示档案」。里面没有真实患者。重新载入会换掉演示，不会动你自己导入的报告。")
                }

                settingsCard("档案") {
                    Button("删除全部档案", role: .destructive) { confirmDeleteAll = true }
                    note("会删掉这台设备上这份档案库里的报告。若正在同步，其他设备上的副本也会消失。")
                }

                settingsCard("关于") {
                    settingRow("版本", versionText)
                    note("体检档案是个人查看工具，不是医院系统，也不提供诊断。参考区间以你保存的原报告为准。")
                }
            }
            .padding(28)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(Theme.paper)
    }

    private func settingsCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.ink)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .archiveCard(elevated: true)
    }

    private func settingRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(Theme.muted)
            Spacer(minLength: 16)
            Text(value)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.trailing)
        }
        .font(.body)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var iosPage: some View {
        Form {
            Section {
                LabeledContent("存储", value: cloud.storeMode.title)
                LabeledContent("iCloud", value: cloud.accountTitle)
                Text(cloud.detail)
                    .font(.callout)
                    .foregroundStyle(Theme.muted)
                if cloud.accountStatus == .noAccount {
                    Text(cloud.signInHint)
                        .font(.callout)
                        .foregroundStyle(Theme.ink)
                }
                if let checked = cloud.checkedAt {
                    Text("检查于 \(Formatters.day(checked))")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Button("重新检查 iCloud") {
                    Task { await cloud.refresh() }
                }
                if showMigration {
                    Text("已把本机备用库里的档案搬进 iCloud 私有库。")
                        .font(.callout)
                    Button("知道了") { showMigration = false }
                }
            } header: {
                Text("同步")
            } footer: {
                Text("档案在当前 Apple ID 的私有数据库里。没有公共库，也不会把报告送到医院接口或其他服务器。文字识别在这台设备上完成。")
            }

            if case .local(let reason) = cloud.storeMode {
                Section("为什么还没进 iCloud") {
                    Text("开发者需要在 Xcode 的 Signing & Capabilities 里选择 Team，打开 iCloud，勾选 CloudKit，容器使用下面的 ID，然后重新运行。未登录 iCloud 时仍然可以建档；容器创建失败时，档案会留在本机备用库，之后不会自动搬走，除非私有库恢复可用。")
                        .font(.callout)
                    DisclosureGroup("系统说明") {
                        Text(reason)
                            .font(.footnote)
                            .textSelection(.enabled)
                    }
                }
            } else if case .memory(let reason) = cloud.storeMode {
                Section("临时内存") {
                    Text("现在的档案在离开应用后会消失。\(reason)")
                        .font(.callout)
                }
            }

            Section("容器") {
                Text(AppIdentity.cloudKitContainerID)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                Button(copied ? "已拷贝" : "拷贝容器 ID") {
                    PlatformImage.copy(AppIdentity.cloudKitContainerID)
                    copied = true
                }
                LabeledContent("App Group") {
                    Text(SharedInbox.isAppGroupAvailable ? "可用" : "未启用")
                }
                Text("分享扩展要把文件先放进 \(AppIdentity.appGroupID)。主应用、Mac 目标和分享扩展都要勾选同一个 App Group。")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }

            Section {
                LabeledContent("可见档案", value: "\(reports.count) 份")
                LabeledContent("其中演示", value: "\(sampleCount) 份")
                Button("载入演示数据") { confirmSamples = true }
                if sampleCount > 0 {
                    Button("移除演示数据", role: .destructive) { removeSamples() }
                }
            } header: {
                Text("演示")
            } footer: {
                Text("演示档案使用虚构的临江市医院和青禾体检中心，受检者写的是「演示档案」。里面没有真实患者。重新载入会换掉演示，不会动你自己导入的报告。")
            }

            Section {
                Button("删除全部档案", role: .destructive) { confirmDeleteAll = true }
            } footer: {
                Text("会删掉这台设备上这份档案库里的报告。若正在同步，其他设备上的副本也会消失。")
            }

            Section("关于") {
                LabeledContent("版本", value: versionText)
                Text("体检档案是个人查看工具，不是医院系统，也不提供诊断。参考区间以你保存的原报告为准。")
                    .font(.callout)
                    .foregroundStyle(Theme.muted)
            }
        }
        .navigationTitle("设置")
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
    }

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private func loadSamples() {
        do {
            try SampleArchive.install(into: modelContext)
            importer.toast = "已载入演示档案"
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func removeSamples() {
        do {
            try SampleArchive.remove(from: modelContext)
            importer.toast = "已移除演示档案"
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func deleteAll() {
        do {
            try ArchiveActions.deleteAll(in: modelContext)
            importer.waitingCount = 0
            importer.toast = "已清空档案"
        } catch {
            errorText = error.localizedDescription
        }
    }
}
