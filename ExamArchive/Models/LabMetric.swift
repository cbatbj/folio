import Foundation
import SwiftData

@Model
final class LabMetric {
    var recordID: UUID = UUID()
    var name: String = ""
    var valueText: String = ""
    var numericValue: Double?
    var unit: String = ""
    var referenceLow: Double?
    var referenceHigh: Double?
    var referenceText: String = ""
    var measuredAt: Date = Date()
    var createdAt: Date = Date()
    var report: ExamReport?

    init(
        recordID: UUID = UUID(),
        name: String = "",
        valueText: String = "",
        numericValue: Double? = nil,
        unit: String = "",
        referenceLow: Double? = nil,
        referenceHigh: Double? = nil,
        referenceText: String = "",
        measuredAt: Date = Date(),
        createdAt: Date = Date()
    ) {
        self.recordID = recordID
        self.name = name
        self.valueText = valueText
        self.numericValue = numericValue
        self.unit = unit
        self.referenceLow = referenceLow
        self.referenceHigh = referenceHigh
        self.referenceText = referenceText
        self.measuredAt = measuredAt
        self.createdAt = createdAt
    }

    var status: RangeStatus {
        RangeStatus.evaluate(value: numericValue, low: referenceLow, high: referenceHigh)
    }
}
