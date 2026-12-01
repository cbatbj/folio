import PhotosUI
import SwiftData
import SwiftUI

struct ReportDetailView: View {
    let reportID: UUID
    var selection: Binding<UUID?>? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(ImportCoordinator.self) private var importer
    @Environment(\.macPaneActive) private var macPaneActive
    @Query(sort: \ExamReport.examDate, order: .reverse) private var reports: [ExamReport]

    @State private var editor: DetailEditor?
    @State private var confirmDelete = false
    @State private var showOriginal = false
    @State private var attachFiles = false
    @State private var attachPhotos = false
    @State private var attachCamera = false
    @State private var attachPhoto: PhotosPickerItem?
    @State private var trendName: String?

    private var report: ExamReport? {
        reports.first { $0.recordID == reportID }
    }

    var body: some View {
        Group {
            if let report {
                detail(report)
            } else {
                ContentUnavailableView {
                    Label("这份档案已经不在了", systemImage: "doc.questionmark")
                } description: {
                    Text("它可能刚被删除。")
                }
            }
        }
        .background(Theme.paper)
        #if os(iOS)
        .navigationTitle(report?.title ?? "档案")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(item: $editor) { item in
            switch item {
            case .info:
                ReportInfoSheet(reportID: reportID)
            case .metric(let metricID):
                MetricEditorSheet(reportID: reportID, metricID: metricID)
            }
        }
        .sheet(isPresented: $showOriginal) {
            NavigationStack {
                if let data = report?.fileData {
                    FilePreview(
                        data: data,
                        contentType: report?.contentType ?? "",
                        filename: report?.sourceFileName ?? ""
                    )
                    .navigationTitle("原始报告")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showOriginal = false }
                        }
                    }
                }
            }
            .environment(\.locale, Locale(identifier: "zh-CN"))
            #if os(macOS)
            .frame(minWidth: 720, minHeight: 480)
            #endif
        }
        .modifier(
            IntakeChrome(
                showFiles: $attachFiles,
                showPhotos: $attachPhotos,
                photoItem: $attachPhoto,
                showCamera: $attachCamera,
                allowsMultiple: false,
                onFile: { file in
                    importer.receive(file: file, intent: .update(reportID), context: modelContext)
                },
                onFailure: { importer.errorMessage = $0 }
            )
        )
        .sheet(isPresented: Binding(
            get: { trendName != nil },
            set: { if !$0 { trendName = nil } }
        )) {
            NavigationStack {
                if let trendName {
                    MetricTrendView(canonicalName: trendName)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") { self.trendName = nil }
                            }
                        }
                }
            }
            .environment(\.locale, Locale(identifier: "zh-CN"))
            #if os(macOS)
            .frame(minWidth: 640, minHeight: 480)
            #endif
        }
        .confirmationDialog("删除这份档案？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除档案", role: .destructive, action: deleteReport)
            Button("取消", role: .cancel) {}
        } message: {
            Text("原件和指标会一起删除。如果开着 iCloud，其他设备上的副本也会在同步后消失。")
        }
    }

    @ViewBuilder
    private func detail(_ report: ExamReport) -> some View {
        #if os(macOS)
        macDetail(report)
        #else
        listDetail(report)
        #endif
    }

    private func macDetail(_ report: ExamReport) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(report.title.isEmpty ? "未命名报告" : report.title)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Formatters.day(report.examDate))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                    if report.isSample {
                        Text("这是虚构的演示档案，数值不是任何人的检查结果。")
                            .font(.callout)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.bottom, 4)
                sectionLabel("原件")
                originalSection(report)
                sectionLabel("资料")
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("检查日期", value: Formatters.day(report.examDate))
                    LabeledContent("类型", value: report.examType.title)
                    if !report.facilityName.isEmpty {
                        LabeledContent("机构", value: report.facilityName)
                    }
                    if !report.notes.isEmpty {
                        Text(report.notes)
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button("编辑资料") { editor = .info }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .archiveCard(elevated: true)
                if report.outOfRangeCount > 0 {
                    Text("\(report.outOfRangeCount) 项超出这份报告里填写的参考区间。")
                        .foregroundStyle(Theme.danger)
                }
                sectionLabel("指标")
                if report.sortedMetrics.isEmpty {
                    Text("还没有指标。对照原件写下名称、结果、单位和参考区间。")
                        .foregroundStyle(Theme.muted)
                }
                ForEach(report.sortedMetrics, id: \.recordID) { metric in
                    metricRow(metric)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contextMenu {
                            Button("编辑") { editor = .metric(metric.recordID) }
                            Button("删除", role: .destructive) { delete(metric) }
                        }
                }
                Button("添加指标") { editor = .metric(nil) }
                Text("指标日期默认同检查日期，可以在编辑里单独改。趋势按名称归并，例如 WBC 和白细胞计数会画在一起。")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                if !report.ocrText.isEmpty {
                    sectionLabel("识别文本")
                    Text(report.ocrText)
                        .font(.callout)
                        .foregroundStyle(Theme.muted)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
        .toolbar {
            if macPaneActive {
                ToolbarItem(placement: .primaryAction) {
                    moreMenu(report)
                }
            }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(Theme.ink)
    }

    private func moreMenu(_ report: ExamReport) -> some View {
        Menu("更多", systemImage: "ellipsis.circle") {
            Button("编辑资料", systemImage: "pencil") { editor = .info }
            Button("添加指标", systemImage: "plus") { editor = .metric(nil) }
            if report.hasOriginal {
                Button("重新识别并追加", systemImage: "text.viewfinder") { rerecognize(report) }
            }
            Divider()
            Button("删除档案", systemImage: "trash", role: .destructive) { confirmDelete = true }
        }
        .accessibilityLabel("更多操作")
    }

    @ViewBuilder
    private func listDetail(_ report: ExamReport) -> some View {
        List {
            if report.isSample {
                Section {
                    Text("这是虚构的演示档案，数值不是任何人的检查结果。")
                        .font(.callout)
                        .foregroundStyle(Theme.muted)
                }
            }
            Section("原件") {
                originalSection(report)
            }
            Section("资料") {
                LabeledContent("检查日期", value: Formatters.day(report.examDate))
                LabeledContent("类型", value: report.examType.title)
                if !report.facilityName.isEmpty {
                    LabeledContent("机构", value: report.facilityName)
                }
                if !report.notes.isEmpty {
                    Text(report.notes)
                        .foregroundStyle(Theme.ink)
                }
                Button("编辑资料") { editor = .info }
            }
            if report.outOfRangeCount > 0 {
                Section {
                    Text("\(report.outOfRangeCount) 项超出这份报告里填写的参考区间。")
                        .foregroundStyle(Theme.danger)
                }
            }
            Section {
                if report.sortedMetrics.isEmpty {
                    Text("还没有指标。对照原件写下名称、结果、单位和参考区间。")
                        .foregroundStyle(Theme.muted)
                }
                ForEach(report.sortedMetrics, id: \.recordID) { metric in
                    metricRow(metric)
                        .swipeActions {
                            Button("编辑") { editor = .metric(metric.recordID) }
                                .tint(Theme.accent)
                            Button("删除", role: .destructive) { delete(metric) }
                        }
                        .contextMenu {
                            Button("编辑") { editor = .metric(metric.recordID) }
                            Button("删除", role: .destructive) { delete(metric) }
                        }
                }
                Button("添加指标") { editor = .metric(nil) }
            } header: {
                Text("指标")
            } footer: {
                Text("指标日期默认同检查日期，可以在编辑里单独改。趋势按名称归并，例如 WBC 和白细胞计数会画在一起。")
            }
            if !report.ocrText.isEmpty {
                Section("识别文本") {
                    Text(report.ocrText)
                        .font(.callout)
                        .foregroundStyle(Theme.muted)
                        .textSelection(.enabled)
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .scrollContentBackground(.hidden)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                moreMenu(report)
            }
        }
    }

    @ViewBuilder
    private func originalSection(_ report: ExamReport) -> some View {
        if report.hasOriginal, let data = report.fileData {
            VStack(alignment: .leading, spacing: 8) {
                FilePreview(
                    data: data,
                    contentType: report.contentType,
                    filename: report.sourceFileName,
                    interactive: false
                )
                    .frame(maxWidth: .infinity)
                    .frame(height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                HStack {
                    Text(report.sourceFileName.isEmpty ? "原始文件" : report.sourceFileName)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                    Spacer()
                    Text(Formatters.bytes(data.count))
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                HStack {
                    Button("全屏查看") { showOriginal = true }
                    attachMenu
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("还没有原件")
                    .font(.headline)
                Text("可以补上 PDF 或照片，也可以只保留手填的指标。")
                    .font(.callout)
                    .foregroundStyle(Theme.muted)
                attachMenu
            }
        }
    }

    private var attachMenu: some View {
        Menu("补充原件") {
            Button("从文件", systemImage: "folder") { attachFiles = true }
            Button("从相册", systemImage: "photo") { attachPhotos = true }
            #if os(iOS)
            Button("拍摄", systemImage: "camera") {
                if CameraAccess.isAvailable {
                    attachCamera = true
                } else {
                    importer.errorMessage = "这台设备没有可用的相机。"
                }
            }
            #endif
        }
    }

    private func metricRow(_ metric: LabMetric) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(metric.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                StatusBadge(status: metric.status)
            }
            Text(valueLine(metric))
                .font(.body)
                .foregroundStyle(Theme.ink)
            Text("参考 \(Formatters.reference(text: metric.referenceText, low: metric.referenceLow, high: metric.referenceHigh))")
                .font(.caption)
                .foregroundStyle(Theme.muted)
            HStack {
                if !Calendar.current.isDate(metric.measuredAt, inSameDayAs: report?.examDate ?? metric.measuredAt) {
                    Text(Formatters.day(metric.measuredAt))
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                #if os(macOS)
                Button("历次结果") {
                    trendName = AnalyteCatalog.canonical(metric.name)
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.borderless)
                #else
                NavigationLink(value: LibraryRoute.trend(AnalyteCatalog.canonical(metric.name))) {
                    Text("历次结果")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
                #endif
                Button("编辑") { editor = .metric(metric.recordID) }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func valueLine(_ metric: LabMetric) -> String {
        let value = metric.valueText.isEmpty ? "未填结果" : metric.valueText
        if metric.unit.isEmpty { return value }
        return "\(value) \(metric.unit)"
    }

    private func delete(_ metric: LabMetric) {
        do {
            try ArchiveActions.deleteMetric(metric, in: modelContext)
        } catch {
            importer.errorMessage = error.localizedDescription
        }
    }

    private func deleteReport() {
        guard let report else { return }
        do {
            try ArchiveActions.deleteReport(report, in: modelContext)
            selection?.wrappedValue = nil
            dismiss()
        } catch {
            importer.errorMessage = error.localizedDescription
        }
    }

    private func rerecognize(_ report: ExamReport) {
        guard let data = report.fileData, !data.isEmpty else {
            importer.errorMessage = "这份档案没有原件，没法重新识别。"
            return
        }
        let file = LoadedFile(data: data, filename: report.sourceFileName, contentType: report.contentType)
        importer.receive(file: file, intent: .update(report.recordID), context: modelContext)
    }
}

private enum DetailEditor: Identifiable {
    case info
    case metric(UUID?)

    var id: String {
        switch self {
        case .info:
            "info"
        case .metric(let metricID):
            "metric-\(metricID?.uuidString ?? "new")"
        }
    }
}
