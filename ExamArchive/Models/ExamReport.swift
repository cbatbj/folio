import Foundation
import SwiftData

@Model
final class ExamReport {
    var recordID: UUID = UUID()
    var title: String = ""
    var examDate: Date = Date()
    var examTypeRaw: String = ExamType.other.rawValue
    var facilityName: String = ""
    var notes: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var sourceFileName: String = ""
    var contentType: String = ""
    var ocrText: String = ""
    var isSample: Bool = false
    var fileChecksum: String = ""
    @Attribute(.externalStorage) var fileData: Data?
    @Attribute(.externalStorage) var thumbnailData: Data?

    @Relationship(deleteRule: .cascade, inverse: \LabMetric.report)
    var metrics: [LabMetric]? = []

    init(
        recordID: UUID = UUID(),
        title: String = "",
        examDate: Date = Date(),
        examType: ExamType = .other,
        facilityName: String = "",
        notes: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        sourceFileName: String = "",
        contentType: String = "",
        ocrText: String = "",
        isSample: Bool = false,
        fileChecksum: String = "",
        fileData: Data? = nil,
        thumbnailData: Data? = nil
    ) {
        self.recordID = recordID
        self.title = title
        self.examDate = examDate
        self.examTypeRaw = examType.rawValue
        self.facilityName = facilityName
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sourceFileName = sourceFileName
        self.contentType = contentType
        self.ocrText = ocrText
        self.isSample = isSample
        self.fileChecksum = fileChecksum
        self.fileData = fileData
        self.thumbnailData = thumbnailData
        self.metrics = []
    }

    var examType: ExamType {
        get { ExamType(rawValue: examTypeRaw) ?? .other }
        set { examTypeRaw = newValue.rawValue }
    }

    var sortedMetrics: [LabMetric] {
        (metrics ?? []).sorted { lhs, rhs in
            let left = AnalyteCatalog.order(of: lhs.name)
            let right = AnalyteCatalog.order(of: rhs.name)
            if left != right { return left < right }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    var outOfRangeCount: Int {
        (metrics ?? []).filter { $0.status == .low || $0.status == .high }.count
    }

    var hasOriginal: Bool {
        guard let fileData else { return false }
        return !fileData.isEmpty
    }
}
