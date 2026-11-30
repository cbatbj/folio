import SwiftUI
import PhotosUI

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
                .frame(width: 188)
            Divider()
            switch section {
            case .library:
                LibraryList(selection: $reportID)
                    .frame(minWidth: 280, idealWidth: 360, maxWidth: 440)
                    .layoutPriority(0)
                Divider()
                Group {
                    if let reportID {
                        ReportDetailView(reportID: reportID, selection: $reportID)
                    } else {
                        LibraryPlaceholder()
                    }
                }
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            case .trends:
                MacTrendsPane()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .settings:
                SettingsView()
                    .formStyle(.grouped)
                    .frame(maxWidth: 760, maxHeight: .infinity, alignment: .top)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.paper)
            }
        }
        .frame(minWidth: 960, minHeight: 620)
        .background(Theme.paper)
    }
}

private struct MacSidebar: View {
    @Binding var section: ShellSection

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("体检档案")
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 10)
            ForEach(ShellSection.allCases) { item in
                Button {
                    section = item
                } label: {
                    Label(item.title, systemImage: item.symbol)
                        .font(.body.weight(section == item ? .semibold : .regular))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            section == item ? Theme.accent.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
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
