import SwiftUI

struct ImportReviewView: View {
    @Bindable var draft: ReportDraft
    @Environment(ImportCoordinator.self) private var importer
    @Environment(\.modelContext) private var modelContext
    @State private var confirmDiscard = false
    @State private var showOriginal = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if draft.data.isEmpty {
                        Text("这是一份没有原件的档案。可以先记下指标，以后再补 PDF 或照片。")
                            .font(.callout)
                            .foregroundStyle(Theme.muted)
                    } else {
                        FilePreview(data: draft.data, contentType: draft.contentType, filename: draft.filename)
                            .frame(height: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button("查看原件") { showOriginal = true }
                            .font(.callout)
                    }
                    if let duplicate = draft.duplicateTitle {
                        Text("档案里已经有同一份文件「\(duplicate)」。仍可以再存一份。")
                            .font(.callout)
                            .foregroundStyle(Theme.ink)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    if case .update = draft.intent {
                        Text("勾选的指标会追加到这份档案，已有的同名指标不会被覆盖。")
                            .font(.callout)
                            .foregroundStyle(Theme.muted)
                    }
                    ocrBanner
                    fields
                    metricsHeader
                    if draft.metrics.isEmpty {
                        Text(emptyMetricsText)
                            .font(.callout)
                            .foregroundStyle(Theme.muted)
                    }
                    ForEach($draft.metrics) { $metric in
                        MetricDraftCard(metric: $metric) {
                            draft.userTouchedMetrics = true
                            draft.metrics.removeAll { $0.id == metric.id }
                        }
                        .onChange(of: metric.name) { _, _ in draft.userTouchedMetrics = true }
                        .onChange(of: metric.valueText) { _, _ in draft.userTouchedMetrics = true }
                        .onChange(of: metric.included) { _, _ in draft.userTouchedMetrics = true }
                    }
                    Text("参考区间按原报告填写。应用不会把不同单位换算成同一个数。")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .padding(16)
                .padding(.bottom, 80)
            }
            .background(Theme.paper)
            .navigationTitle(draft.intent == .create ? "核对新报告" : "追加到档案")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { requestDiscard() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if case .running = draft.ocrState {
                        Text("识别还在进行，现在保存也会留下原件。")
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                    }
                    Button(action: save) {
                        Text(draft.intent == .create ? "保存到档案" : "保存原件并追加指标")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)
            }
        }
        .environment(\.locale, Locale(identifier: "zh-CN"))
        .interactiveDismissDisabled(true)
        .confirmationDialog("放弃这次导入？", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("放弃", role: .destructive) { importer.discardDraft() }
            Button("继续编辑", role: .cancel) {}
        } message: {
            Text("还没保存的原件和指标会丢掉。相册或文件里的原本还在。")
        }
        .alert("还不能保存", isPresented: Binding(
            get: { errorText != nil },
            set: { if !$0 { errorText = nil } }
        )) {
            Button("好") { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
        .sheet(isPresented: $showOriginal) {
            NavigationStack {
                FilePreview(data: draft.data, contentType: draft.contentType, filename: draft.filename)
                    .navigationTitle("原始报告")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showOriginal = false }
                        }
                    }
            }
        }
    }

    private var emptyMetricsText: String {
        switch draft.ocrState {
        case .running:
            "正在从原件里找指标…"
        case .finished(let count) where count == 0:
            "没有识别出可填的指标。可以直接手写，或从常见项目里选。"
        case .failed:
            "识别没有完成。可以直接手写指标。"
        default:
            "还没有指标。保存原件后也可以再补。"
        }
    }

    @ViewBuilder
    private var ocrBanner: some View {
        switch draft.ocrState {
        case .idle, .skipped:
            EmptyView()
        case .running:
            Label("正在这台设备上识别文字…", systemImage: "text.viewfinder")
                .font(.callout)
                .foregroundStyle(Theme.accent)
        case .finished(let count):
            VStack(alignment: .leading, spacing: 6) {
                Text(count == 0 ? "没有识别出文字。" : "识别到一段文字，请核对下面的指标。医院表格经常会认错。")
                    .font(.callout)
                    .foregroundStyle(Theme.ink)
                if draft.userTouchedMetrics, draft.lastParse != nil {
                    Button("用识别结果重新填写指标") { importer.reapplySuggestions() }
                        .font(.callout)
                }
            }
        case .failed(let message):
            Text(message)
                .font(.callout)
                .foregroundStyle(Theme.ink)
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 12) {
            labeled("标题") {
                TextField("例如：血液检查", text: titleBinding)
            }
            ChineseDatePicker(title: "检查日期", selection: dateBinding)
            Picker("检查类型", selection: typeBinding) {
                ForEach(ExamType.allCases) { type in
                    Text(type.title).tag(type)
                }
            }
            labeled("机构") {
                TextField("医院或体检中心", text: facilityBinding)
            }
            labeled("备注") {
                TextField("可选", text: $draft.notes, axis: .vertical)
                    .lineLimit(2...4)
            }
        }
        .archiveCard()
    }

    private var metricsHeader: some View {
        HStack {
            Text("指标")
                .font(.headline)
            Spacer()
            Menu("常见项目") {
                ForEach(AnalyteCatalog.all) { analyte in
                    Button(analyte.canonicalName) { addCatalog(analyte) }
                }
            }
            Button("添加一项") {
                draft.userTouchedMetrics = true
                draft.metrics.append(MetricDraft(included: true))
            }
        }
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { draft.title },
            set: { newValue in
                draft.titleEdited = true
                draft.title = newValue
            }
        )
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { draft.examDate },
            set: { newValue in
                if !Calendar.current.isDate(newValue, inSameDayAs: draft.examDate) {
                    draft.dateEdited = true
                }
                draft.examDate = newValue
            }
        )
    }

    private var typeBinding: Binding<ExamType> {
        Binding(
            get: { draft.examType },
            set: { newValue in
                draft.typeEdited = true
                draft.examType = newValue
            }
        )
    }

    private var facilityBinding: Binding<String> {
        Binding(
            get: { draft.facility },
            set: { newValue in
                draft.facilityEdited = true
                draft.facility = newValue
            }
        )
    }

    private func labeled(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.muted)
            content()
        }
    }

    private func addCatalog(_ analyte: Analyte) {
        draft.userTouchedMetrics = true
        draft.metrics.append(
            MetricDraft(
                included: true,
                name: analyte.canonicalName,
                unit: analyte.unit,
                referenceText: analyte.referenceText
            )
        )
    }

    private func requestDiscard() {
        let untouchedManual = draft.data.isEmpty && draft.metrics.isEmpty && draft.notes.isEmpty && draft.facility.isEmpty
        if untouchedManual {
            importer.discardDraft()
        } else {
            confirmDiscard = true
        }
    }

    private func save() {
        do {
            let recordID = try ArchiveActions.save(draft: draft, in: modelContext)
            PlatformImage.successHaptic()
            importer.noteSaved(recordID: recordID)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct MetricDraftCard: View {
    @Binding var metric: MetricDraft
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle("采用这项", isOn: $metric.included)
                    .font(.subheadline.weight(.medium))
                Spacer()
                StatusBadge(status: metric.status)
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("删除这项")
            }
            TextField("项目名称", text: $metric.name)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            HStack {
                TextField("结果", text: $metric.valueText)
                    .autocorrectionDisabled()
                TextField("单位", text: $metric.unit)
                    .frame(maxWidth: 120)
                Menu {
                    ForEach(AnalyteCatalog.commonUnits, id: \.self) { unit in
                        Button(unit) { metric.unit = unit }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }
                .accessibilityLabel("选择单位")
            }
            TextField("参考区间，例如 3.5-9.5 或 <5.2", text: $metric.referenceText)
                .autocorrectionDisabled()
            Text(caption)
                .font(.caption)
                .foregroundStyle(metric.status.isOutside ? Theme.danger : Theme.muted)
        }
        .opacity(metric.included ? 1 : 0.55)
        .archiveCard()
    }

    private var caption: String {
        let range = ReferenceParser.parse(metric.referenceText)
        if metric.valueText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "结果还空着。不勾选就不会保存。"
        }
        if range.low == nil && range.high == nil && !metric.referenceText.isEmpty {
            return "参考区间没能解析成上下限，仍会保存原文，趋势图里不会标出超范围。"
        }
        return "判断：\(metric.status.title)。边界值算在范围内。"
    }
}
