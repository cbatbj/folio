import SwiftUI
import PhotosUI
#if os(macOS)
import AppKit
#endif

struct RootView: View {
    @Environment(ImportCoordinator.self) private var importer
    @Environment(CloudStatusMonitor.self) private var cloud
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        @Bindable var importer = importer
        shell
            .tint(Theme.accent)
            .environment(\.locale, Locale(identifier: "zh-CN"))
            .modifier(
                IntakeChrome(
                    showFiles: $importer.showFiles,
                    showPhotos: $importer.showPhotos,
                    photoItem: $photoItem,
                    showCamera: $importer.showCamera,
                    allowsMultiple: true,
                    onFile: { file in
                        importer.receive(file: file, intent: .create, context: modelContext)
                    },
                    onFailure: { importer.errorMessage = $0 }
                )
            )
            .sheet(item: $importer.draft) { draft in
                ImportReviewView(draft: draft)
                    .environment(\.modelContext, modelContext)
                    .environment(\.locale, Locale(identifier: "zh-CN"))
                    #if os(macOS)
                    .frame(minWidth: 640, minHeight: 720)
                    #endif
            }
            .alert(
                "没能完成",
                isPresented: Binding(
                    get: { importer.errorMessage != nil },
                    set: { if !$0 { importer.errorMessage = nil } }
                )
            ) {
                Button("好") { importer.errorMessage = nil }
            } message: {
                Text(importer.errorMessage ?? "")
            }
            .overlay(alignment: .bottom) { toast }
            .onOpenURL { url in
                importer.receive(urls: [url], intent: .create, context: modelContext)
            }
            .onAppear(perform: installRelay)
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                importer.pullInbox()
            }
            .task {
                await cloud.refresh()
                importer.pullInbox()
            }
            .onChange(of: importer.toast) { _, text in
                guard let text else { return }
                Task {
                    try? await Task.sleep(for: .seconds(2.4))
                    if importer.toast == text {
                        importer.toast = nil
                    }
                }
            }
    }

    @ViewBuilder
    private var shell: some View {
        #if os(macOS)
        MacShell()
        #else
        PhoneShell()
        #endif
    }

    @ViewBuilder
    private var toast: some View {
        if let text = importer.toast {
            Text(text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.card, in: Capsule())
                .overlay(Capsule().stroke(Theme.line))
                .padding(.bottom, 24)
                .accessibilityAddTraits(.isStaticText)
        }
    }

    private func installRelay() {
        InboxRelay.shared.handler = { url in
            importer.receive(urls: [url], intent: .create, context: modelContext)
        }
    }
}

enum ShellSection: String, CaseIterable, Identifiable {
    case library
    case trends
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: "档案"
        case .trends: "趋势"
        case .settings: "设置"
        }
    }

    var symbol: String {
        switch self {
        case .library: "folder"
        case .trends: "chart.xyaxis.line"
        case .settings: "gearshape"
        }
    }
}

struct PhoneShell: View {
    var body: some View {
        TabView {
            LibraryTab()
                .tabItem { Label("档案", systemImage: "folder") }
            TrendsTab()
                .tabItem { Label("趋势", systemImage: "chart.xyaxis.line") }
            NavigationStack {
                SettingsView()
            }
            .tabItem { Label("设置", systemImage: "gearshape") }
        }
    }
}

struct MacShell: View {
    @State private var section: ShellSection = .library
    @State private var reportID: UUID?

    var body: some View {
        HStack(spacing: 0) {
            MacSidebar(section: $section)
                .frame(width: 208)
            Divider()
            ZStack {
                libraryPanes
                    .opacity(section == .library ? 1 : 0)
                    .allowsHitTesting(section == .library)
                    .accessibilityHidden(section != .library)
                    .environment(\.macPaneActive, section == .library)
                    .zIndex(section == .library ? 1 : 0)
                MacTrendsPane()
                    .opacity(section == .trends ? 1 : 0)
                    .allowsHitTesting(section == .trends)
                    .accessibilityHidden(section != .trends)
                    .environment(\.macPaneActive, section == .trends)
                    .zIndex(section == .trends ? 1 : 0)
                SettingsView()
                    .opacity(section == .settings ? 1 : 0)
                    .allowsHitTesting(section == .settings)
                    .accessibilityHidden(section != .settings)
                    .environment(\.macPaneActive, section == .settings)
                    .zIndex(section == .settings ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.16), value: section)
        }
        .frame(minWidth: 960, minHeight: 620)
        .background(Theme.paper)
        .navigationTitle("体检档案")
        .onAppear(perform: pinWindowTitle)
        .onChange(of: section) { _, _ in pinWindowTitle() }
        .onChange(of: reportID) { _, _ in pinWindowTitle() }
    }

    /// 档案列和详情一直留在视图树上，切走时只是藏起来。回来不用重新查询、解码缩略图或重建 PDF。
    private var libraryPanes: some View {
        HSplitView {
            LibraryList(selection: $reportID)
                .frame(minWidth: 280, idealWidth: 360, maxWidth: 520)
            Group {
                if let reportID {
                    ReportDetailView(reportID: reportID, selection: $reportID)
                } else {
                    LibraryPlaceholder()
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pinWindowTitle() {
        #if os(macOS)
        for window in NSApplication.shared.windows where window.isVisible {
            window.title = "体检档案"
        }
        #endif
    }
}

private struct MacSidebar: View {
    @Binding var section: ShellSection

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "heart.text.square.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 32, height: 32)
                    .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("体检档案")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text("个人查看")
                        .font(.caption2)
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 14)
            ForEach(ShellSection.allCases) { item in
                let selected = section == item
                Button {
                    section = item
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol)
                            .font(.body.weight(.medium))
                            .frame(width: 22)
                        Text(item.title)
                            .font(.body.weight(selected ? .semibold : .regular))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(selected ? Theme.accent : Theme.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        selected ? Theme.accent.opacity(0.12) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.card)
        .accessibilityElement(children: .contain)
    }
}

@MainActor
final class InboxRelay {
    static let shared = InboxRelay()
    var handler: ((URL) -> Void)?

    func accept(_ url: URL) {
        handler?(url)
    }
}
