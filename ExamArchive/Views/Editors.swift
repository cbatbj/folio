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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称", text: $name)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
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
                    DatePicker("日期", selection: $date, displayedComponents: .date)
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
            .navigationTitle(metricID == nil ? "添加指标" : "编辑指标")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || valueText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear(perform: load)
            .alert("没能保存", isPresented: Binding(
                get: { errorText != nil },
                set: { if !$0 { errorText = nil } }
            )) {
                Button("好") { errorText = nil }
            } message: {
                Text(errorText ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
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
        NavigationStack {
            Form {
                TextField("标题", text: $title)
                DatePicker("检查日期", selection: $date, displayedComponents: .date)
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
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                }
            }
            .onAppear(perform: load)
            .alert("没能保存", isPresented: Binding(
                get: { errorText != nil },
                set: { if !$0 { errorText = nil } }
            )) {
                Button("好") { errorText = nil }
            } message: {
                Text(errorText ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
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
