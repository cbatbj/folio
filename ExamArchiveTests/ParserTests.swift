import XCTest
@testable import ExamArchive

final class LabValueTests: XCTestCase {
    func testClosedRangeAndFullwidth() {
        let range = ReferenceParser.parse("１３０～１７５")
        XCTAssertEqual(range.low, 130)
        XCTAssertEqual(range.high, 175)
    }

    func testUpperAndLowerBounds() {
        let upper = ReferenceParser.parse("＜5.2")
        XCTAssertNil(upper.low)
        XCTAssertEqual(upper.high, 5.2)
        let lower = ReferenceParser.parse("≥1.0")
        XCTAssertEqual(lower.low, 1.0)
        XCTAssertNil(lower.high)
    }

    func testValueIgnoresArrow() {
        XCTAssertEqual(ValueParser.number(from: "126 ↓"), 126)
        XCTAssertEqual(ValueParser.number(from: "11.2↑"), 11.2)
    }

    func testInclusiveBoundaryIsNormal() {
        XCTAssertEqual(RangeStatus.evaluate(value: 130, low: 130, high: 175), .normal)
        XCTAssertEqual(RangeStatus.evaluate(value: 129.9, low: 130, high: 175), .low)
        XCTAssertEqual(RangeStatus.evaluate(value: 5.2, low: nil, high: 5.2), .normal)
        XCTAssertEqual(RangeStatus.evaluate(value: 5.3, low: nil, high: 5.2), .high)
        XCTAssertEqual(RangeStatus.evaluate(value: 1, low: nil, high: nil), .unknown)
        XCTAssertEqual(RangeStatus.evaluate(value: nil, low: 1, high: 2), .unknown)
    }
}

final class MetricParserTests: XCTestCase {
    func testBloodLineWithScientificUnit() throws {
        let line = MetricLine.format(name: "白细胞计数", value: "6.5", unit: "×10^9/L", reference: "3.5-9.5")
        let metric = try XCTUnwrap(MetricParser.parse(line).metrics.first)
        XCTAssertEqual(metric.name, "白细胞计数")
        XCTAssertEqual(metric.valueText, "6.5")
        XCTAssertEqual(metric.unit, "×10^9/L")
        XCTAssertEqual(metric.referenceText, "3.5-9.5")
        XCTAssertEqual(metric.included, true)
    }

    func testAliasDoesNotSplitHemoglobinAndHbA1c() throws {
        let hba = try XCTUnwrap(MetricParser.parse("HbA1c  5.4  %  4.0-6.0").metrics.first)
        XCTAssertEqual(hba.name, "糖化血红蛋白")
        XCTAssertEqual(hba.valueText, "5.4")

        let hb = try XCTUnwrap(MetricParser.parse("Hb  140  g/L  130-175").metrics.first)
        XCTAssertEqual(hb.name, "血红蛋白")
        XCTAssertEqual(hb.valueText, "140")
    }

    func testCholesterolUpperBound() throws {
        let metric = try XCTUnwrap(MetricParser.parse("总胆固醇  5.9  mmol/L  <5.2").metrics.first)
        XCTAssertEqual(metric.name, "总胆固醇")
        XCTAssertEqual(metric.valueText, "5.9")
        let range = ReferenceParser.parse(metric.referenceText)
        XCTAssertNil(range.low)
        XCTAssertEqual(range.high, 5.2)
        XCTAssertEqual(
            RangeStatus.evaluate(value: ValueParser.number(from: metric.valueText), low: range.low, high: range.high),
            .high
        )
    }

    func testSampleLowHemoglobin() throws {
        let line = MetricLine.format(name: "血红蛋白", value: "121", unit: "g/L", reference: "130-175")
        let metric = try XCTUnwrap(MetricParser.parse(line).metrics.first)
        XCTAssertEqual(metric.valueText, "121")
        let range = ReferenceParser.parse(metric.referenceText)
        XCTAssertEqual(RangeStatus.evaluate(value: 121, low: range.low, high: range.high), .low)
    }

    func testWeakLineIsNotIncludedByDefault() throws {
        let metric = try XCTUnwrap(MetricParser.parse("自定义项目  42  U/L").metrics.first)
        XCTAssertEqual(metric.included, false)
        XCTAssertEqual(metric.valueText, "42")
    }

    func testDateAndImagingGuess() {
        let parsed = MetricParser.parse("检查日期：2025年8月2日\n胸部CT平扫\n未见明确实性结节")
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: try! XCTUnwrap(parsed.suggestedDate))
        XCTAssertEqual(parts.year, 2025)
        XCTAssertEqual(parts.month, 8)
        XCTAssertEqual(parts.day, 2)
        XCTAssertEqual(parsed.suggestedType, .imaging)
    }

    func testFacility() {
        let parsed = MetricParser.parse("临江市第一人民医院体检中心\n血常规")
        XCTAssertEqual(parsed.suggestedFacility, "临江市第一人民医院体检中心")
        XCTAssertEqual(parsed.suggestedType, .blood)
    }

    func testCanonicalGroupsAliasesButKeepsCustomNames() {
        XCTAssertEqual(AnalyteCatalog.canonical("WBC"), "白细胞计数")
        XCTAssertEqual(AnalyteCatalog.canonical("血红蛋白"), "血红蛋白")
        XCTAssertEqual(AnalyteCatalog.canonical("  空腹血糖 "), "空腹葡萄糖")
        XCTAssertEqual(AnalyteCatalog.canonical("我的特殊项目"), "我的特殊项目")
    }
}

final class TrendBuilderTests: XCTestCase {
    func testAliasesShareOneSeriesAndFlagOutliers() {
        let early = date(2025, 3, 18)
        let later = date(2025, 8, 2)
        let rows = [
            TrendInput(name: "WBC", valueText: "5.6", numericValue: 5.6, unit: "×10^9/L", low: 3.5, high: 9.5, referenceText: "3.5-9.5", date: early, reportID: UUID(), reportTitle: "三月"),
            TrendInput(name: "白细胞计数", valueText: "11.2", numericValue: 11.2, unit: "×10^9/L", low: 3.5, high: 9.5, referenceText: "3.5-9.5", date: later, reportID: UUID(), reportTitle: "八月"),
            TrendInput(name: "白细胞计数", valueText: "阴性", numericValue: nil, unit: "", low: nil, high: nil, referenceText: "", date: later, reportID: UUID(), reportTitle: "忽略")
        ]
        let series = TrendBuilder.series(from: rows)
        XCTAssertEqual(series.count, 1)
        XCTAssertEqual(series[0].canonicalName, "白细胞计数")
        XCTAssertEqual(series[0].points.count, 2)
        XCTAssertEqual(series[0].outsideCount, 1)
        XCTAssertEqual(series[0].latest?.status, .high)
        XCTAssertFalse(series[0].mixedUnits)
    }

    func testMixedUnitsAreReported() {
        let rows = [
            TrendInput(name: "葡萄糖", valueText: "5.2", numericValue: 5.2, unit: "mmol/L", low: 3.9, high: 6.1, referenceText: "3.9-6.1", date: date(2025, 3, 18), reportID: UUID(), reportTitle: "甲"),
            TrendInput(name: "葡萄糖", valueText: "96", numericValue: 96, unit: "mg/dL", low: 70, high: 110, referenceText: "70-110", date: date(2026, 1, 15), reportID: UUID(), reportTitle: "乙")
        ]
        let series = try! XCTUnwrap(TrendBuilder.series(from: rows).first)
        XCTAssertTrue(series.mixedUnits)
        XCTAssertEqual(Set(series.units), Set(["mmol/L", "mg/dL"]))
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Formatters.noon(year, month, day)!
    }
}

final class CloudKitSigningTests: XCTestCase {
    private let container = AppIdentity.cloudKitContainerID

    func testEmptyTeamNeverOpensCloudKit() {
        let entitlements: [String: Any] = [
            "com.apple.developer.icloud-container-identifiers": [container],
            "com.apple.developer.icloud-services": ["CloudKit"]
        ]
        XCTAssertFalse(CloudKitSigning.allowsPrivateContainer(teamID: nil, entitlements: entitlements, containerID: container))
        XCTAssertFalse(CloudKitSigning.allowsPrivateContainer(teamID: "", entitlements: entitlements, containerID: container))
        XCTAssertFalse(CloudKitSigning.allowsPrivateContainer(teamID: "   ", entitlements: entitlements, containerID: container))
    }

    func testTeamWithoutCloudKitEntitlementStaysLocal() {
        XCTAssertFalse(CloudKitSigning.allowsPrivateContainer(teamID: "ABCDE12345", entitlements: [:], containerID: container))
        let other: [String: Any] = [
            "com.apple.developer.icloud-container-identifiers": ["iCloud.example.other"],
            "com.apple.developer.icloud-services": ["CloudKit"]
        ]
        XCTAssertFalse(CloudKitSigning.allowsPrivateContainer(teamID: "ABCDE12345", entitlements: other, containerID: container))
    }

    func testSignedTeamWithPrivateContainerIsAllowed() {
        let entitlements: [String: Any] = [
            "com.apple.developer.icloud-container-identifiers": [container],
            "com.apple.developer.icloud-services": "CloudKit"
        ]
        XCTAssertTrue(CloudKitSigning.allowsPrivateContainer(teamID: "ABCDE12345", entitlements: entitlements, containerID: container))
    }
}
