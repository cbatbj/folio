import Foundation
import Observation
import SwiftData

enum DraftIntent: Equatable {
    case create
    case update(UUID)
}

enum OCRState: Equatable {
    case idle
    case skipped
    case running
    case finished(characters: Int)
    case failed(String)
}

struct MetricDraft: Identifiable, Equatable {
    var id = UUID()
    var included = true
    var name = ""
    var valueText = ""
    var unit = ""
    var referenceText = ""

    var status: RangeStatus {
        let range = ReferenceParser.parse(referenceText)
        return RangeStatus.evaluate(value: ValueParser.number(from: valueText), low: range.low, high: range.high)
    }
}

@MainActor
@Observable
final class ReportDraft: Identifiable {
    let id = UUID()
    var intent: DraftIntent
    var title: String
    var titleEdited = false
    var examDate: Date
    var dateEdited = false
    var examType: ExamType
    var typeEdited = false
    var facility: String
    var facilityEdited = false
    var notes: String
    var filename: String
    var contentType: String
    var data: Data
    var ocrText = ""
    var ocrState: OCRState = .idle
    var metrics: [MetricDraft] = []
    var userTouchedMetrics = false
    var lastParse: ParseResult?
    var holdingID: UUID?
    var duplicateTitle: String?
    var existingCanonicalNames: Set<String> = []

    init(intent: DraftIntent, file: LoadedFile) {
        self.intent = intent
        self.title = ((file.filename as NSString).deletingPathExtension).isEmpty ? "" : (file.filename as NSString).deletingPathExtension
        self.examDate = Date()
        self.examType = .other
        self.facility = ""
        self.notes = ""
        self.filename = file.filename
        self.contentType = file.contentType
        self.data = file.data
    }
}

@MainActor
@Observable
final class ImportCoordinator {
    var draft: ReportDraft?
    var showFiles = false
    var showPhotos = false
    var showCamera = false
    var errorMessage: String?
    var toast: String?
    var waitingCount = 0
    var savedRecordID: UUID?

    private var ocrTask: Task<Void, Never>?

    private var recentChecksums: [String: Date] = [:]

    func pullInbox() {
        SharedInbox.adoptGroupInbox()
        waitingCount = HoldingInbox.count()
    }

    func openNextHolding(context: ModelContext) {
        waitingCount = HoldingInbox.count()
        guard draft == nil else {
            toast = "先完成正在核对的这份。"
            return
        }
        guard let item = HoldingInbox.list().first else { return }
        guard let file = HoldingInbox.read(item.id), !file.data.isEmpty else {
            HoldingInbox.remove(item.id)
            waitingCount = HoldingInbox.count()
            return
        }
        open(file, intent: .create, holdingID: item.id, context: context)
    }

    func beginManual() {
        guard draft == nil else {
            errorMessage = "先完成正在核对的这份，再新建档案。"
            return
        }
        let draft = ReportDraft(intent: .create, file: LoadedFile(data: Data(), filename: "", contentType: ""))
        draft.title = ""
        draft.examType = .checkup
        draft.ocrState = .skipped
        self.draft = draft
    }

    func receive(urls: [URL], intent: DraftIntent, context: ModelContext) {
        for url in urls {
            do {
                let file = try FileIntake.load(url: url)
                receive(file: file, intent: intent, context: context)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func receive(file: LoadedFile, intent: DraftIntent, context: ModelContext) {
        if case .create = intent, shouldSkipDuplicateEvent(file.data) { return }
        if draft != nil {
            queue([file])
            if case .update = intent {
                errorMessage = "先完成正在核对的这份。新文件已放进待整理。"
            } else {
                toast = "已收下，等当前这份核对完再整理。"
            }
            return
        }
        open(file, intent: intent, holdingID: nil, context: context)
    }

    func discardDraft() {
        ocrTask?.cancel()
        if let holdingID = draft?.holdingID {
            HoldingInbox.remove(holdingID)
        }
        draft = nil
        waitingCount = HoldingInbox.count()
    }

    func noteSaved(recordID: UUID) {
        if let holdingID = draft?.holdingID {
            HoldingInbox.remove(holdingID)
        }
        ocrTask?.cancel()
        draft = nil
        waitingCount = HoldingInbox.count()
        savedRecordID = recordID
        toast = "已保存到档案"
    }

    func reapplySuggestions() {
        guard let draft, let parsed = draft.lastParse else { return }
        draft.userTouchedMetrics = false
        draft.metrics = []
        merge(parsed.metrics, into: draft)
    }

    private func shouldSkipDuplicateEvent(_ data: Data) -> Bool {
        let sum = FileIntake.checksum(data)
        guard !sum.isEmpty else { return false }
        let now = Date()
        recentChecksums = recentChecksums.filter { now.timeIntervalSince($0.value) < 6 }
        if recentChecksums[sum] != nil { return true }
        recentChecksums[sum] = now
        return false
    }

    private func queue(_ files: [LoadedFile]) {
        for file in files {
            do {
                try HoldingInbox.write(file)
            } catch {
                errorMessage = "有一份文件没能暂存：\(error.localizedDescription)"
            }
        }
        waitingCount = HoldingInbox.count()
    }

    private func open(_ file: LoadedFile, intent: DraftIntent, holdingID: UUID?, context: ModelContext) {
        let draft = ReportDraft(intent: intent, file: file)
        draft.holdingID = holdingID
        if case .update(let id) = intent, let report = ArchiveActions.report(id: id, in: context) {
            draft.title = report.title
            draft.titleEdited = true
            draft.examDate = report.examDate
            draft.dateEdited = true
            draft.examType = report.examType
            draft.typeEdited = true
            draft.facility = report.facilityName
            draft.facilityEdited = !report.facilityName.isEmpty
            draft.notes = report.notes
            draft.existingCanonicalNames = Set((report.metrics ?? []).map { AnalyteCatalog.canonical($0.name) })
        }
        if !file.data.isEmpty {
            let sum = FileIntake.checksum(file.data)
            draft.duplicateTitle = ArchiveActions.duplicateTitle(checksum: sum, in: context)
        }
        self.draft = draft
        startOCR(for: draft)
        waitingCount = HoldingInbox.count()
    }

    private func startOCR(for draft: ReportDraft) {
        ocrTask?.cancel()
        guard !draft.data.isEmpty else {
            draft.ocrState = .skipped
            return
        }
        draft.ocrState = .running
        let token = draft.id
        let data = draft.data
        let type = draft.contentType
        let filename = draft.filename
        ocrTask = Task {
            let outcome = await OCRService.recognize(data: data, contentType: type, filename: filename)
            guard !Task.isCancelled, self.draft?.id == token, let draft = self.draft else { return }
            draft.ocrText = String(outcome.text.prefix(100_000))
            if outcome.text.isEmpty {
                draft.ocrState = outcome.failure == nil ? .finished(characters: 0) : .failed(outcome.failure ?? "")
            } else {
                draft.ocrState = .finished(characters: outcome.text.count)
            }
            let parsed = MetricParser.parse(outcome.text)
            draft.lastParse = parsed
            if !draft.titleEdited, !parsed.suggestedTitle.isEmpty {
                draft.title = parsed.suggestedTitle
            }
            if !draft.dateEdited, let date = parsed.suggestedDate {
                draft.examDate = date
            }
            if !draft.typeEdited {
                draft.examType = parsed.suggestedType
            }
            if !draft.facilityEdited, let facility = parsed.suggestedFacility, !facility.isEmpty {
                draft.facility = facility
            }
            merge(parsed.metrics, into: draft)
        }
    }

    private func merge(_ incoming: [ParsedMetric], into draft: ReportDraft) {
        let mapped: [MetricDraft] = incoming.map { item in
            var metric = MetricDraft(
                included: item.included,
                name: item.name,
                valueText: item.valueText,
                unit: item.unit,
                referenceText: item.referenceText
            )
            if draft.existingCanonicalNames.contains(AnalyteCatalog.canonical(item.name)) {
                metric.included = false
            }
            return metric
        }
        if !draft.userTouchedMetrics {
            draft.metrics = mapped
            return
        }
        var seen = Set(draft.metrics.map { AnalyteCatalog.canonical($0.name) })
        for metric in mapped {
            let key = AnalyteCatalog.canonical(metric.name)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            draft.metrics.append(metric)
        }
    }
}
