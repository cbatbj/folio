import Foundation
import os
import SwiftData

private let storeLogger = Logger(subsystem: AppIdentity.bundleID, category: "store")

@MainActor
final class ArchiveStore {
    let container: ModelContainer
    let mode: RuntimeStoreMode
    let didMigrate: Bool
    static let migrationFlag = "ExamArchive.didMigrateLocalFallback"

    init() {
        let schema = Schema([ExamReport.self, LabMetric.self])
        if AppIdentity.isRunningTests {
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            do {
                container = try ModelContainer(for: schema, configurations: [memory])
            } catch {
                fatalError("测试用的内存档案库没有创建成功：\(error)")
            }
            mode = .memory(reason: "单元测试")
            didMigrate = false
            return
        }

        guard AppIdentity.canUsePrivateCloudKit else {
            storeLogger.log("没有开发者 Team ID 或 CloudKit 容器权限，直接使用本机备用库")
            let fallback = Self.fallbackContainer(schema: schema, reason: AppIdentity.localStoreReason)
            container = fallback.container
            mode = fallback.mode
            didMigrate = false
            return
        }

        let cloud = ModelConfiguration(
            schema: schema,
            cloudKitDatabase: .private(AppIdentity.cloudKitContainerID)
        )
        do {
            let cloudContainer = try ModelContainer(for: schema, configurations: [cloud])
            let migrated = Self.migrateLocalFallback(into: cloudContainer, schema: schema)
            container = cloudContainer
            mode = .cloudKit
            didMigrate = migrated
            if migrated {
                UserDefaults.standard.set(true, forKey: Self.migrationFlag)
            }
            storeLogger.log("已打开 CloudKit 私有库")
            return
        } catch {
            storeLogger.error("CloudKit 私有库不可用：\(error.localizedDescription, privacy: .public)")
            let fallback = Self.fallbackContainer(schema: schema, reason: error.localizedDescription)
            container = fallback.container
            mode = fallback.mode
            didMigrate = false
        }
    }

    private static func fallbackContainer(schema: Schema, reason: String) -> (container: ModelContainer, mode: RuntimeStoreMode) {
        let local = ModelConfiguration("ExamArchiveLocal", schema: schema, cloudKitDatabase: .none)
        if let localContainer = try? ModelContainer(for: schema, configurations: [local]) {
            return (localContainer, .local(reason: reason))
        }
        let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        if let memoryContainer = try? ModelContainer(for: schema, configurations: [memory]) {
            return (memoryContainer, .memory(reason: reason))
        }
        fatalError("连临时档案库也没有创建成功。")
    }

    /// 启用 iCloud 之前存进备用库的档案，在私有库可用后按 UUID 搬一次。搬成功才删备用库。
    private static func migrateLocalFallback(into destinationContainer: ModelContainer, schema: Schema) -> Bool {
        let localConfig = ModelConfiguration("ExamArchiveLocal", schema: schema, cloudKitDatabase: .none)
        guard let sourceContainer = try? ModelContainer(for: schema, configurations: [localConfig]) else { return false }
        let source = ModelContext(sourceContainer)
        let destination = ModelContext(destinationContainer)
        guard let reports = try? source.fetch(FetchDescriptor<ExamReport>()), !reports.isEmpty else { return false }
        let existing: [ExamReport]
        do {
            existing = try destination.fetch(FetchDescriptor<ExamReport>())
        } catch {
            storeLogger.error("读取私有库失败，跳过迁移")
            return false
        }
        let existingIDs = Set(existing.map(\.recordID))
        var copied = 0
        for report in reports where !existingIDs.contains(report.recordID) {
            let copy = ExamReport(
                recordID: report.recordID,
                title: report.title,
                examDate: report.examDate,
                examType: report.examType,
                facilityName: report.facilityName,
                notes: report.notes,
                createdAt: report.createdAt,
                updatedAt: report.updatedAt,
                sourceFileName: report.sourceFileName,
                contentType: report.contentType,
                ocrText: report.ocrText,
                isSample: report.isSample,
                fileChecksum: report.fileChecksum,
                fileData: report.fileData,
                thumbnailData: report.thumbnailData
            )
            destination.insert(copy)
            for metric in report.metrics ?? [] {
                let metricCopy = LabMetric(
                    recordID: metric.recordID,
                    name: metric.name,
                    valueText: metric.valueText,
                    numericValue: metric.numericValue,
                    unit: metric.unit,
                    referenceLow: metric.referenceLow,
                    referenceHigh: metric.referenceHigh,
                    referenceText: metric.referenceText,
                    measuredAt: metric.measuredAt,
                    createdAt: metric.createdAt
                )
                destination.insert(metricCopy)
                metricCopy.report = copy
            }
            copied += 1
        }
        if copied > 0 {
            do {
                try destination.save()
            } catch {
                storeLogger.error("写入迁移结果失败：\(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        for report in reports {
            source.delete(report)
        }
        do {
            try source.save()
        } catch {
            storeLogger.error("清理备用库失败，下次启动会按 UUID 跳过已搬过的档案")
        }
        return copied > 0
    }
}

enum ArchiveError: LocalizedError {
    case missingReport
    case invalidMetric
    case save(String)

    var errorDescription: String? {
        switch self {
        case .missingReport:
            "找不到这份档案，可能刚刚被删掉了。"
        case .invalidMetric:
            "有勾选的指标还没写名称或结果。可以补上，或者取消勾选。"
        case .save(let message):
            "没能保存：\(message)"
        }
    }
}

@MainActor
enum ArchiveActions {
    static func report(id: UUID, in context: ModelContext) -> ExamReport? {
        let reports = (try? context.fetch(FetchDescriptor<ExamReport>())) ?? []
        return reports.first { $0.recordID == id }
    }

    static func duplicateTitle(checksum: String, in context: ModelContext) -> String? {
        guard !checksum.isEmpty else { return nil }
        let reports = (try? context.fetch(FetchDescriptor<ExamReport>())) ?? []
        return reports.first { $0.fileChecksum == checksum }?.title
    }

    @discardableResult
    static func save(draft: ReportDraft, in context: ModelContext) throws -> UUID {
        try validate(draft)
        let id: UUID
        switch draft.intent {
        case .create:
            id = try create(draft, in: context)
        case .update(let existing):
            try update(existing, draft: draft, in: context)
            id = existing
        }
        try persist(context, droppingFileFor: id)
        return id
    }

    static func deleteReport(_ report: ExamReport, in context: ModelContext) throws {
        context.delete(report)
        try persist(context)
    }

    static func deleteMetric(_ metric: LabMetric, in context: ModelContext) throws {
        context.delete(metric)
        try persist(context)
    }

    static func saveMetric(
        reportID: UUID,
        metricID: UUID?,
        name: String,
        valueText: String,
        unit: String,
        referenceText: String,
        measuredAt: Date,
        in context: ModelContext
    ) throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanValue = valueText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanValue.isEmpty else { throw ArchiveError.invalidMetric }
        guard let report = report(id: reportID, in: context) else { throw ArchiveError.missingReport }
        let range = ReferenceParser.parse(referenceText)
        if let metricID, let metric = (report.metrics ?? []).first(where: { $0.recordID == metricID }) {
            metric.name = cleanName
            metric.valueText = cleanValue
            metric.numericValue = ValueParser.number(from: cleanValue)
            metric.unit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
            metric.referenceLow = range.low
            metric.referenceHigh = range.high
            metric.referenceText = range.text
            metric.measuredAt = measuredAt
        } else {
            let metric = LabMetric(
                name: cleanName,
                valueText: cleanValue,
                numericValue: ValueParser.number(from: cleanValue),
                unit: unit.trimmingCharacters(in: .whitespacesAndNewlines),
                referenceLow: range.low,
                referenceHigh: range.high,
                referenceText: range.text,
                measuredAt: measuredAt
            )
            context.insert(metric)
            metric.report = report
        }
        report.updatedAt = Date()
        try persist(context)
    }

    static func updateInfo(
        reportID: UUID,
        title: String,
        examDate: Date,
        examType: ExamType,
        facility: String,
        notes: String,
        in context: ModelContext
    ) throws {
        guard let report = report(id: reportID, in: context) else { throw ArchiveError.missingReport }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        report.title = cleanTitle.isEmpty ? "未命名报告" : cleanTitle
        report.examDate = examDate
        report.examType = examType
        report.facilityName = facility.trimmingCharacters(in: .whitespacesAndNewlines)
        report.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        report.updatedAt = Date()
        try persist(context)
    }

    static func deleteAll(in context: ModelContext) throws {
        let reports = try context.fetch(FetchDescriptor<ExamReport>())
        reports.forEach { context.delete($0) }
        try persist(context)
        HoldingInbox.removeAll()
    }

    private static func persist(_ context: ModelContext, droppingFileFor reportID: UUID? = nil) throws {
        do {
            try context.save()
        } catch {
            if let reportID,
               let report = report(id: reportID, in: context),
               report.fileData != nil || report.thumbnailData != nil {
                report.fileData = nil
                report.thumbnailData = nil
                do {
                    try context.save()
                    return
                } catch {
                    context.rollback()
                    throw ArchiveError.save(error.localizedDescription)
                }
            }
            context.rollback()
            throw ArchiveError.save(error.localizedDescription)
        }
    }

    private static func validate(_ draft: ReportDraft) throws {
        for metric in draft.metrics where metric.included {
            let name = metric.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = metric.valueText.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || value.isEmpty {
                throw ArchiveError.invalidMetric
            }
        }
    }

    private static func create(_ draft: ReportDraft, in context: ModelContext) throws -> UUID {
        let id = UUID()
        let report = baseReport(from: draft, recordID: id, createdAt: Date())
        context.insert(report)
        try appendMetrics(from: draft, to: report, in: context)
        return id
    }

    private static func update(_ id: UUID, draft: ReportDraft, in context: ModelContext) throws {
        guard let report = report(id: id, in: context) else { throw ArchiveError.missingReport }
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        report.title = title.isEmpty ? report.title : title
        report.examDate = draft.examDate
        report.examType = draft.examType
        report.facilityName = draft.facility.trimmingCharacters(in: .whitespacesAndNewlines)
        report.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        report.updatedAt = Date()
        if !draft.data.isEmpty {
            report.fileData = draft.data
            report.sourceFileName = draft.filename
            report.contentType = draft.contentType
            report.fileChecksum = FileIntake.checksum(draft.data)
            report.thumbnailData = Thumbnailer.make(data: draft.data, contentType: draft.contentType, filename: draft.filename)
        }
        if !draft.ocrText.isEmpty {
            report.ocrText = draft.ocrText
        }
        try appendMetrics(from: draft, to: report, in: context)
    }

    private static func baseReport(from draft: ReportDraft, recordID: UUID, createdAt: Date) -> ExamReport {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasFile = !draft.data.isEmpty
        return ExamReport(
            recordID: recordID,
            title: title.isEmpty ? "未命名报告" : title,
            examDate: draft.examDate,
            examType: draft.examType,
            facilityName: draft.facility.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: draft.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: createdAt,
            updatedAt: createdAt,
            sourceFileName: hasFile ? draft.filename : "",
            contentType: hasFile ? draft.contentType : "",
            ocrText: String(draft.ocrText.prefix(100_000)),
            isSample: false,
            fileChecksum: hasFile ? FileIntake.checksum(draft.data) : "",
            fileData: hasFile ? draft.data : nil,
            thumbnailData: hasFile ? Thumbnailer.make(data: draft.data, contentType: draft.contentType, filename: draft.filename) : nil
        )
    }

    private static func appendMetrics(from draft: ReportDraft, to report: ExamReport, in context: ModelContext) throws {
        for metricDraft in draft.metrics {
            guard metricDraft.included else { continue }
            let name = metricDraft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = metricDraft.valueText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !value.isEmpty else { continue }
            let range = ReferenceParser.parse(metricDraft.referenceText)
            let metric = LabMetric(
                name: name,
                valueText: value,
                numericValue: ValueParser.number(from: value),
                unit: metricDraft.unit.trimmingCharacters(in: .whitespacesAndNewlines),
                referenceLow: range.low,
                referenceHigh: range.high,
                referenceText: range.text,
                measuredAt: draft.examDate
            )
            context.insert(metric)
            metric.report = report
        }
    }
}

#if DEBUG
@MainActor
enum PreviewData {
    static let container: ModelContainer = {
        let schema = Schema([ExamReport.self, LabMetric.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try! ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        try? SampleArchive.install(into: context)
        return container
    }()
}
#endif
