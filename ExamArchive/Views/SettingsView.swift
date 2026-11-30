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
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle("设置")
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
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
