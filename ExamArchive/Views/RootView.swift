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
    @State private var section: ShellSection? = .library
    @State private var reportID: UUID?
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $section) {
                Label("档案", systemImage: "folder").tag(ShellSection.library)
                Label("趋势", systemImage: "chart.xyaxis.line").tag(ShellSection.trends)
                Label("设置", systemImage: "gearshape").tag(ShellSection.settings)
            }
            .navigationTitle("体检档案")
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } content: {
            LibraryList(selection: $reportID)
                .navigationSplitViewColumnWidth(min: 320, ideal: 400, max: 520)
        } detail: {
            switch section ?? .library {
            case .library:
                NavigationStack {
                    Group {
                        if let reportID {
                            ReportDetailView(reportID: reportID, selection: $reportID)
                        } else {
                            LibraryPlaceholder()
                        }
                    }
                    .archiveDestinations()
                }
            case .trends:
                TrendsTab()
            case .settings:
                NavigationStack {
                    SettingsView()
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: section) { _, new in
            columns = (new ?? .library) == .library ? .all : .doubleColumn
        }
        .frame(minWidth: 960, minHeight: 640)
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
