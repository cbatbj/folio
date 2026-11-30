import Foundation

struct TrendInput: Equatable {
    var name: String
    var valueText: String
    var numericValue: Double?
    var unit: String
    var low: Double?
    var high: Double?
    var referenceText: String
    var date: Date
    var reportID: UUID
    var reportTitle: String
}

struct TrendPoint: Identifiable, Equatable {
    var id: String
    var date: Date
    var value: Double
    var valueText: String
    var unit: String
    var low: Double?
    var high: Double?
    var referenceText: String
    var status: RangeStatus
    var reportID: UUID
    var reportTitle: String
}

struct TrendSeries: Identifiable, Equatable {
    var canonicalName: String
    var displayName: String
    var points: [TrendPoint]
    var units: [String]
    var latest: TrendPoint? {
        points.max { $0.date < $1.date }
    }

    var id: String { canonicalName }

    var outsideCount: Int {
        points.filter(\.status.isOutside).count
    }

    var mixedUnits: Bool {
        Set(units.filter { !$0.isEmpty }).count > 1
    }
}

enum TrendBuilder {
    static func series(from rows: [TrendInput]) -> [TrendSeries] {
        let groups = Dictionary(grouping: rows) { AnalyteCatalog.canonical($0.name) }
        return groups.compactMap { key, rows in
            guard !key.isEmpty else { return nil }
            let points = rows.compactMap { row -> TrendPoint? in
                guard let value = row.numericValue else { return nil }
                return TrendPoint(
                    id: "\(row.reportID.uuidString)-\(key)-\(row.date.timeIntervalSince1970)",
                    date: row.date,
                    value: value,
                    valueText: row.valueText,
                    unit: row.unit,
                    low: row.low,
                    high: row.high,
                    referenceText: row.referenceText,
                    status: RangeStatus.evaluate(value: value, low: row.low, high: row.high),
                    reportID: row.reportID,
                    reportTitle: row.reportTitle
                )
            }
            .sorted { $0.date < $1.date }
            guard !points.isEmpty else { return nil }
            let display = mostCommonName(in: rows) ?? key
            let units = Array(Set(points.map(\.unit).filter { !$0.isEmpty })).sorted()
            return TrendSeries(canonicalName: key, displayName: display, points: points, units: units)
        }
        .sorted { lhs, rhs in
            let left = lhs.latest?.date ?? .distantPast
            let right = rhs.latest?.date ?? .distantPast
            if left != right { return left > right }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }

    static func rows(from reports: [ExamReport]) -> [TrendInput] {
        reports.flatMap { report in
            (report.metrics ?? []).map { metric in
                TrendInput(
                    name: metric.name,
                    valueText: metric.valueText,
                    numericValue: metric.numericValue,
                    unit: metric.unit,
                    low: metric.referenceLow,
                    high: metric.referenceHigh,
                    referenceText: metric.referenceText,
                    date: metric.measuredAt,
                    reportID: report.recordID,
                    reportTitle: report.title
                )
            }
        }
    }

    private static func mostCommonName(in rows: [TrendInput]) -> String? {
        let counts = Dictionary(grouping: rows.map(\.name).filter { !$0.isEmpty }, by: { $0 }).mapValues(\.count)
        return counts.max { lhs, rhs in
            if lhs.value == rhs.value {
                return lhs.key.count > rhs.key.count
            }
            return lhs.value < rhs.value
        }?.key
    }
}
