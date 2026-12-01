import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LibraryTab: View {
    @State private var selection: UUID?

    var body: some View {
        NavigationSplitView {
            LibraryList(selection: $selection)
                .navigationTitle("档案")
                .navigationSplitViewColumnWidth(min: 300, ideal: 380, max: 480)
        } detail: {
            NavigationStack {
                Group {
                    if let selection {
                        ReportDetailView(reportID: selection, selection: $selection)
                    } else {
                        LibraryPlaceholder()
                    }
                }
                .archiveDestinations()
            }
        }
        .navigationSplitViewStyle(.balanced)
    }
}

struct LibraryPlaceholder: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.text")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 64, height: 64)
                .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text("选一份档案")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text("中间按日期排列。点开一份后，原件、指标和识别文本会出现在这里，可以上下滚动看完。")
                .font(.body)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
    }
}

private enum LibraryFilter: Hashable {
    case all
    case type(ExamType)
    case outOfRange

    var title: String {
        switch self {
        case .all: "全部"
        case .type(let type): type.title
        case .outOfRange: "超出参考"
        }
    }
}

struct LibraryList: View {
    @Binding var selection: UUID?
    @Environment(ImportCoordinator.self) private var importer
    @Environment(CloudStatusMonitor.self) private var cloud
    @Environment(\.modelContext) private var modelContext
    @Environment(\.macPaneActive) private var macPaneActive
    @Query(sort: \ExamReport.examDate, order: .reverse) private var reports: [ExamReport]
    @State private var query = ""
    @State private var filter: LibraryFilter = .all
    @State private var dropHover = false
    @State private var pendingDelete: UUID?

    var body: some View {
        column
        .toolbar {
            if macPaneActive {
                toolbar
            }
        }
        .confirmationDialog(
            "删除这份档案？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除档案", role: .destructive) { deletePending() }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("原件和指标会一起删除。如果开着 iCloud，其他设备上的副本也会在同步后消失。")
        }
        .onDrop(of: [.pdf, .image, .fileURL], isTargeted: $dropHover) { providers in
            Task { @MainActor in
                for provider in providers {
                    do {
                        let file = try await FileIntake.load(provider: provider)
                        importer.receive(file: file, intent: .create, context: modelContext)
                    } catch {
                        importer.errorMessage = error.localizedDescription
                    }
                }
            }
            return true
        }
        .overlay {
            if dropHover {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: reports.map(\.recordID)) { _, ids in
            guard let current = selection, !ids.contains(current) else { return }
            if current == importer.savedRecordID { return }
            selection = nil
        }
        .onChange(of: importer.savedRecordID) { _, id in
            if let id { selection = id }
        }
    }

    private var showsCloudBanner: Bool {
        guard cloud.checkedAt != nil else { return false }
        if case .cloudKit = cloud.storeMode, cloud.accountStatus == .available { return false }
        return true
    }

    private var visibleReports: [ExamReport] {
        reports.filter { report in
            switch filter {
            case .all:
                break
            case .type(let type):
                if report.examType != type { return false }
            case .outOfRange:
                if report.outOfRangeCount == 0 { return false }
            }
            return matches(report)
        }
    }

    private var addMenu: some View {
        Menu {
            Button("从文件导入", systemImage: "folder") { importer.showFiles = true }
            Button("从相册选择", systemImage: "photo") { importer.showPhotos = true }
            #if os(iOS)
            Button("拍摄报告", systemImage: "camera") { openCamera() }
            #endif
            Divider()
            Button("手动建档", systemImage: "square.and.pencil") { importer.beginManual() }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel("添加报告")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            addMenu
        }
    }

    @ViewBuilder
    private var column: some View {
        #if os(macOS)
        macColumn
        #else
        phoneColumn
        #endif
    }

    #if os(macOS)
    private var macColumn: some View {
        VStack(spacing: 0) {
            if showsCloudBanner {
                cloudBanner
            }
            if importer.waitingCount > 0 {
                holdingBanner
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.muted)
                TextField("搜索名称、医院或指标", text: $query)
                    .textFieldStyle(.plain)
                addMenu
                    .menuStyle(.borderlessButton)
                    .frame(width: 28)
            }
            .padding(8)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.line)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            filterBar
            Divider()
            ZStack {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(visibleReports, id: \.recordID) { report in
                            Button {
                                selection = report.recordID
                            } label: {
                                ReportCard(report: report, selected: selection == report.recordID)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("删除", role: .destructive) { pendingDelete = report.recordID }
                            }
                        }
                    }
                    .padding(12)
                }
                if reports.isEmpty {
                    emptyLibrary
                        .padding(12)
                } else if visibleReports.isEmpty {
                    VStack(spacing: 8) {
                        Text("没有符合的档案")
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                        Text(query.isEmpty ? "这个分类下还没有档案。" : "没有和「\(query)」有关的档案。")
                            .font(.callout)
                            .foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.paper)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.paper)
    }
    #endif

    private var phoneColumn: some View {
        list
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if showsCloudBanner {
                        cloudBanner
                    }
                    if importer.waitingCount > 0 {
                        holdingBanner
                    }
                    filterBar
                }
                .background(Theme.paper)
            }
            .background(Theme.paper)
            .searchable(text: $query, prompt: "搜索名称、医院或指标")
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterButton(.all)
                ForEach(ExamType.allCases) { type in
                    filterButton(.type(type))
                }
                filterButton(.outOfRange)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func filterButton(_ item: LibraryFilter) -> some View {
        let selected = filter == item
        return Button(item.title) { filter = item }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color.white : Theme.ink)
            .background(selected ? Theme.accent : Theme.card, in: Capsule())
            .overlay {
                Capsule().stroke(selected ? Color.clear : Theme.line, lineWidth: 1)
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(visibleReports, id: \.recordID) { report in
                ReportCard(report: report)
                    .tag(report.recordID as UUID?)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .contextMenu {
                        Button("删除", role: .destructive) { pendingDelete = report.recordID }
                    }
                    .swipeActions {
                        Button("删除", role: .destructive) { pendingDelete = report.recordID }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if reports.isEmpty {
                emptyLibrary
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.paper)
            } else if visibleReports.isEmpty {
                ContentUnavailableView {
                    Label("没有符合的档案", systemImage: "doc.text.magnifyingglass")
                } description: {
                    Text(query.isEmpty ? "这个分类下还没有档案。" : "没有和「\(query)」有关的档案。")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.paper)
            }
        }
        .refreshable {
            await cloud.refresh()
            importer.pullInbox()
        }
    }

    private var emptyLibrary: some View {
        VStack(spacing: 18) {
            Image(systemName: "heart.text.square")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 76, height: 76)
                .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            VStack(spacing: 8) {
                Text("档案夹是空的")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text("把体检 PDF 或化验单照片放进来，对照原件改指标。想先看趋势，可以载入一套虚构演示数据。")
                    .font(.body)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            HStack(spacing: 10) {
                Button("导入报告") { importer.showFiles = true }
                    .buttonStyle(.borderedProminent)
                Button("载入演示数据") { loadSamples() }
                    .buttonStyle(.bordered)
            }
            Button("手动建档") { importer.beginManual() }
                .font(.callout.weight(.medium))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 16)
    }

    private var cloudBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: cloudSymbol)
                .foregroundStyle(Theme.accent)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(cloudTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text(cloudMessage)
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }

    private var holdingBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "tray.full")
                .foregroundStyle(Theme.accent)
            Text("有 \(importer.waitingCount) 份文件待整理")
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
            Spacer()
            Button("开始整理") {
                importer.openNextHolding(context: modelContext)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var cloudSymbol: String {
        switch cloud.storeMode {
        case .cloudKit:
            cloud.accountStatus == .available ? "icloud" : "icloud.slash"
        case .local, .memory:
            "internaldrive"
        }
    }

    private var cloudTitle: String {
        switch cloud.storeMode {
        case .cloudKit:
            cloud.accountTitle
        case .local:
            "当前只用本机备用库"
        case .memory:
            "当前只放在临时内存"
        }
    }

    private var cloudMessage: String {
        switch cloud.storeMode {
        case .cloudKit:
            if cloud.accountStatus == .noAccount {
                return cloud.signInHint + "未登录也可以先建档。"
            }
            return cloud.detail
        case .local(let reason):
            return "可以导入和查看。要写入 iCloud 私有库，需在 Xcode 打开 iCloud / CloudKit，容器填 \(AppIdentity.cloudKitContainerID)，然后重新运行。\(reason)"
        case .memory:
            return "离开应用后这些档案不会留下。请检查磁盘空间后重新打开。"
        }
    }

    private func matches(_ report: ExamReport) -> Bool {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return true }
        let metricNames = (report.metrics ?? []).map(\.name).joined(separator: " ")
        let haystack = [report.title, report.facilityName, report.notes, report.ocrText, report.examType.title, metricNames]
            .joined(separator: "\n")
        return haystack.localizedStandardContains(keyword)
    }

    private func openCamera() {
        #if os(iOS)
        if CameraAccess.isAvailable {
            importer.showCamera = true
        } else {
            importer.errorMessage = "这台设备没有可用的相机。请改用相册或文件，也可以在真机上拍摄。"
        }
        #endif
    }

    private func loadSamples() {
        do {
            try SampleArchive.install(into: modelContext)
            importer.toast = "已载入演示档案"
        } catch {
            importer.errorMessage = "演示数据没有载入：\(error.localizedDescription)"
        }
    }

    private func deletePending() {
        guard let id = pendingDelete, let report = reports.first(where: { $0.recordID == id }) else {
            pendingDelete = nil
            return
        }
        do {
            try ArchiveActions.deleteReport(report, in: modelContext)
            if selection == id { selection = nil }
            importer.toast = "已删除"
        } catch {
            importer.errorMessage = error.localizedDescription
        }
        pendingDelete = nil
    }
}

struct ReportCard: View {
    let report: ExamReport
    var selected = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            dateBlock
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    TypeChip(type: report.examType)
                    if report.isSample {
                        Text("演示")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.muted)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Theme.line, in: Capsule())
                    }
                    Spacer(minLength: 0)
                }
                Text(report.title.isEmpty ? "未命名报告" : report.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !report.facilityName.isEmpty {
                    Text(report.facilityName)
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                HStack(spacing: 8) {
                    Text("\(report.metrics?.count ?? 0) 项指标")
                    if report.outOfRangeCount > 0 {
                        Text("\(report.outOfRangeCount) 项超出参考")
                            .foregroundStyle(Theme.danger)
                    }
                }
                .font(.caption)
                .foregroundStyle(Theme.muted)
            }
            thumbnail
        }
        .archiveCard(elevated: true)
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(selected ? Theme.accent : Color.clear, lineWidth: 2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var dateBlock: some View {
        VStack(spacing: 0) {
            Text(Formatters.month(report.examDate))
                .font(.caption2.weight(.semibold))
            Text(Formatters.dayNumber(report.examDate))
                .font(.title3.weight(.semibold))
            Text(Formatters.year(report.examDate))
                .font(.caption2)
        }
        .foregroundStyle(Theme.accent)
        .frame(width: 52, height: 64)
        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityLabel(Formatters.day(report.examDate))
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let data = report.thumbnailData, let image = PlatformImage.image(from: data) {
            image
                .resizable()
                .scaledToFill()
                .frame(width: 46, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Theme.line)
                }
                .accessibilityHidden(true)
        }
    }
}
