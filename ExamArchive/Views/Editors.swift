import SwiftData
import SwiftUI

struct MetricEditorSheet: View {
    let reportID: UUID
    var metricID: UUID?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExamReport.examDate, order: .reverse) private var reports: [ExamReport]

    @State private var name = ""
    @State private var valueText = ""
    @State private var unit = ""
    @State private var referenceText = ""
    @State private var date = Date()
    @State private var loaded = false
    @State private var errorText: String?

    private var report: ExamReport? { reports.first { $0.recordID == reportID } }
    private var status: RangeStatus {
        let range = ReferenceParser.parse(referenceText)
        return RangeStatus.evaluate(value: ValueParser.number(from: valueText), low: range.low, high: range.high)
    }

    private var titleText: String { metricID == nil ? "添加指标" : "编辑指标" }
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !valueText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(iOS)
    private var iosBody: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称", text: $name)
                        .textInputAutocapitalization(.never)
                    TextField("结果", text: $valueText)
                    HStack {
                        TextField("单位", text: $unit)
                        Menu("单位") {
                            ForEach(AnalyteCatalog.commonUnits, id: \.self) { item in
                                Button(item) { unit = item }
                            }
                        }
                    }
                    TextField("参考区间", text: $referenceText)
                    ChineseDatePicker(title: "日期", selection: $date)
                } footer: {
                    Text("判断：\(status.title)。没有写成上下限的文字会原样保存，但不会在趋势里标红。")
                }
                Section("常见项目") {
                    ForEach(AnalyteCatalog.all) { analyte in
                        Button(analyte.canonicalName) { apply(analyte) }
                    }
                }
                if metricID != nil {
                    Section {
                        Button("删除这项指标", role: .destructive, action: deleteMetric)
                    }
                }
            }
            .navigationTitle(titleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(!canSave)
                }
            }
            .onAppear(perform: load)
            .alert("没能保存", isPresented: saveAlert, actions: { Button("好") { errorText = nil } }, message: { Text(errorText ?? "") })
        }
        .environment(\.locale, Locale(identifier: "zh-CN"))
    }
    #endif

    private var macBody: some View {
        MacSheetChrome(title: titleText, saveDisabled: !canSave, onCancel: { dismiss() }, onSave: save) {
            VStack(alignment: .leading, spacing: 14) {
                sheetField("名称") {
                    TextField("例如白细胞计数", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
                sheetField("结果") {
                    TextField("数值或文字", text: $valueText)
                        .textFieldStyle(.roundedBorder)
                }
                sheetField("单位") {
                    TextField("例如 g/L", text: $unit)
                        .textFieldStyle(.roundedBorder)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(AnalyteCatalog.commonUnits, id: \.self) { item in
                            Button(item) { unit = item }
                                .buttonStyle(.plain)
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .foregroundStyle(unit == item ? Color.white : Theme.ink)
                                .background(unit == item ? Theme.accent : Theme.card, in: Capsule())
                                .overlay {
                                    Capsule().stroke(unit == item ? Color.clear : Theme.line, lineWidth: 1)
                                }
                        }
                    }
                }
                sheetField("参考区间") {
                    TextField("例如 3.5-9.5 或 <5.2", text: $referenceText)
                        .textFieldStyle(.roundedBorder)
                }
                ChineseDatePicker(title: "日期", selection: $date)
                Text("判断：\(status.title)。没有写成上下限的文字会原样保存，但不会在趋势里标红。")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("常见项目")
                    .font(.headline)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(AnalyteCatalog.all) { analyte in
                            Button(analyte.canonicalName) { apply(analyte) }
                                .buttonStyle(.plain)
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .frame(maxWidth: .infinity)
                                .background(Theme.card, in: Capsule())
                                .overlay { Capsule().stroke(Theme.line) }
                        }
                    }
                }
                .frame(height: 168)
                if metricID != nil {
                    Button("删除这项指标", role: .destructive, action: deleteMetric)
                }
            }
        }
        .onAppear(perform: load)
        .alert("没能保存", isPresented: saveAlert, actions: { Button("好") { errorText = nil } }, message: { Text(errorText ?? "") })
    }

    private var saveAlert: Binding<Bool> {
        Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let report else { return }
        if let metricID, let metric = (report.metrics ?? []).first(where: { $0.recordID == metricID }) {
            name = metric.name
            valueText = metric.valueText
            unit = metric.unit
            referenceText = metric.referenceText
            date = metric.measuredAt
        } else {
            date = report.examDate
        }
    }

    private func apply(_ analyte: Analyte) {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            name = analyte.canonicalName
        }
        if unit.isEmpty { unit = analyte.unit }
        if referenceText.isEmpty { referenceText = analyte.referenceText }
    }

    private func save() {
        do {
            try ArchiveActions.saveMetric(
                reportID: reportID,
                metricID: metricID,
                name: name,
                valueText: valueText,
                unit: unit,
                referenceText: referenceText,
                measuredAt: date,
                in: modelContext
            )
            PlatformImage.successHaptic()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func deleteMetric() {
        guard let metricID, let metric = (report?.metrics ?? []).first(where: { $0.recordID == metricID }) else {
            dismiss()
            return
        }
        do {
            try ArchiveActions.deleteMetric(metric, in: modelContext)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct ReportInfoSheet: View {
    let reportID: UUID

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExamReport.examDate, order: .reverse) private var reports: [ExamReport]
    @State private var title = ""
    @State private var date = Date()
    @State private var type = ExamType.other
    @State private var facility = ""
    @State private var notes = ""
    @State private var loaded = false
    @State private var errorText: String?

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(iOS)
    private var iosBody: some View {
        NavigationStack {
            Form {
                TextField("标题", text: $title)
                ChineseDatePicker(title: "检查日期", selection: $date)
                Picker("类型", selection: $type) {
                    ForEach(ExamType.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                TextField("机构", text: $facility)
                TextField("备注", text: $notes, axis: .vertical)
                    .lineLimit(3...6)
            }
            .navigationTitle("编辑资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save) }
            }
            .onAppear(perform: load)
            .alert("没能保存", isPresented: saveAlert, actions: { Button("好") { errorText = nil } }, message: { Text(errorText ?? "") })
        }
        .environment(\.locale, Locale(identifier: "zh-CN"))
    }
    #endif

    private var macBody: some View {
        MacSheetChrome(title: "编辑资料", onCancel: { dismiss() }, onSave: save) {
            VStack(alignment: .leading, spacing: 14) {
                sheetField("标题") {
                    TextField("报告标题", text: $title)
                        .textFieldStyle(.roundedBorder)
                }
                ChineseDatePicker(title: "检查日期", selection: $date)
                sheetField("类型") {
                    Picker("类型", selection: $type) {
                        ForEach(ExamType.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                sheetField("机构") {
                    TextField("医院或体检中心", text: $facility)
                        .textFieldStyle(.roundedBorder)
                }
                sheetField("备注") {
                    TextField("可选", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.roundedBorder)
                }
            }
        }
        .onAppear(perform: load)
        .alert("没能保存", isPresented: saveAlert, actions: { Button("好") { errorText = nil } }, message: { Text(errorText ?? "") })
    }

    private var saveAlert: Binding<Bool> {
        Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })
    }

    private func load() {
        guard !loaded, let report = reports.first(where: { $0.recordID == reportID }) else { return }
        loaded = true
        title = report.title
        date = report.examDate
        type = report.examType
        facility = report.facilityName
        notes = report.notes
    }

    private func save() {
        do {
            try ArchiveActions.updateInfo(
                reportID: reportID,
                title: title,
                examDate: date,
                examType: type,
                facility: facility,
                notes: notes,
                in: modelContext
            )
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct MacSheetChrome<Content: View>: View {
    var title: String
    var saveDisabled: Bool = false
    var onCancel: () -> Void
    var onSave: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: 8)
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button("保存", action: onSave)
                    .keyboardShortcut(.defaultAction)
                    .disabled(saveDisabled)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
            content()
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.paper)
        .environment(\.locale, Locale(identifier: "zh-CN"))
    }
}

private func sheetField<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
