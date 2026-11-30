import CoreGraphics
import CoreText
import Foundation
import SwiftData

struct SampleMetricSpec {
    var name: String
    var value: String
    var unit: String
    var reference: String
}

struct SampleSpec {
    var id: UUID
    var title: String
    var date: Date
    var type: ExamType
    var facility: String
    var notes: String
    var rows: [SampleMetricSpec]
}

@MainActor
enum SampleArchive {
    static func install(into context: ModelContext) throws {
        try remove(from: context)
        for spec in specs {
            let text = bodyText(for: spec)
            let pdf = renderPDF(spec: spec, body: text)
            let report = ExamReport(
                recordID: spec.id,
                title: spec.title,
                examDate: spec.date,
                examType: spec.type,
                facilityName: spec.facility,
                notes: spec.notes,
                sourceFileName: "演示-\(spec.title).pdf",
                contentType: "com.adobe.pdf",
                ocrText: "演示数据，非真实报告\n" + text,
                isSample: true,
                fileChecksum: pdf.isEmpty ? "" : FileIntake.checksum(pdf),
                fileData: pdf.isEmpty ? nil : pdf,
                thumbnailData: pdf.isEmpty ? nil : Thumbnailer.make(data: pdf, contentType: "com.adobe.pdf", filename: "demo.pdf")
            )
            context.insert(report)
            for (offset, row) in spec.rows.enumerated() {
                let range = ReferenceParser.parse(row.reference)
                let metric = LabMetric(
                    recordID: UUID(uuidString: String(format: "B1000000-0000-4000-8000-%012d", specIndex(spec.id) * 100 + offset + 1)) ?? UUID(),
                    name: row.name,
                    valueText: row.value,
                    numericValue: ValueParser.number(from: row.value),
                    unit: row.unit,
                    referenceLow: range.low,
                    referenceHigh: range.high,
                    referenceText: row.reference,
                    measuredAt: spec.date
                )
                context.insert(metric)
                metric.report = report
            }
        }
        try context.save()
    }

    static func remove(from context: ModelContext) throws {
        let reports = try context.fetch(FetchDescriptor<ExamReport>())
        let ids = Set(specs.map(\.id))
        for report in reports where report.isSample || ids.contains(report.recordID) {
            context.delete(report)
        }
        try context.save()
    }

    private static func specIndex(_ id: UUID) -> Int {
        specs.firstIndex { $0.id == id } ?? 0
    }

    private static func bodyText(for spec: SampleSpec) -> String {
        var lines = [
            "受检者：演示档案",
            "机构：\(spec.facility)",
            "检查日期：\(Formatters.day(spec.date))",
            "类别：\(spec.type.title)",
            spec.notes
        ]
        lines.append(contentsOf: spec.rows.map {
            MetricLine.format(name: $0.name, value: $0.value, unit: $0.unit, reference: $0.reference)
        })
        return lines.joined(separator: "\n")
    }

    private static func renderPDF(spec: SampleSpec, body: String) -> Data {
        var media = CGRect(x: 0, y: 0, width: 595, height: 842)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &media, nil) else { return Data() }
        ctx.beginPDFPage(nil)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(media)

        ctx.saveGState()
        ctx.translateBy(x: 90, y: 280)
        ctx.rotate(by: 0.45)
        draw("演示数据", x: 0, y: 0, size: 42, medium: true, color: CGColor(gray: 0.9, alpha: 1), ctx: ctx)
        ctx.restoreGState()

        let teal = CGColor(red: 0.055, green: 0.42, blue: 0.40, alpha: 1)
        let ink = CGColor(red: 0.11, green: 0.14, blue: 0.19, alpha: 1)
        let muted = CGColor(red: 0.37, green: 0.42, blue: 0.47, alpha: 1)
        ctx.setFillColor(teal)
        ctx.fill(CGRect(x: 0, y: 790, width: 595, height: 52))
        draw("体检档案", x: 40, y: 810, size: 18, medium: true, color: CGColor(gray: 1, alpha: 1), ctx: ctx)
        draw("虚构样例，不能用于诊断", x: 360, y: 812, size: 11, medium: false, color: CGColor(gray: 1, alpha: 1), ctx: ctx)

        var y: CGFloat = 750
        draw(spec.title, x: 40, y: y, size: 20, medium: true, color: ink, ctx: ctx)
        y -= 28
        draw(spec.facility, x: 40, y: y, size: 12, medium: false, color: muted, ctx: ctx)
        y -= 20
        draw("检查日期 \(Formatters.day(spec.date))    \(spec.type.title)", x: 40, y: y, size: 12, medium: false, color: ink, ctx: ctx)
        y -= 18
        draw("受检者  演示档案", x: 40, y: y, size: 12, medium: false, color: ink, ctx: ctx)
        y -= 16
        ctx.setStrokeColor(teal)
        ctx.setLineWidth(1)
        ctx.move(to: CGPoint(x: 40, y: y))
        ctx.addLine(to: CGPoint(x: 555, y: y))
        ctx.strokePath()
        y -= 26
        draw("项目", x: 40, y: y, size: 11, medium: true, color: muted, ctx: ctx)
        draw("结果", x: 230, y: y, size: 11, medium: true, color: muted, ctx: ctx)
        draw("单位", x: 330, y: y, size: 11, medium: true, color: muted, ctx: ctx)
        draw("参考区间", x: 430, y: y, size: 11, medium: true, color: muted, ctx: ctx)
        y -= 8
        ctx.setStrokeColor(CGColor(gray: 0.85, alpha: 1))
        ctx.move(to: CGPoint(x: 40, y: y))
        ctx.addLine(to: CGPoint(x: 555, y: y))
        ctx.strokePath()
        y -= 22
        for row in spec.rows {
            draw(row.name, x: 40, y: y, size: 12, medium: false, color: ink, ctx: ctx)
            draw(row.value, x: 230, y: y, size: 12, medium: true, color: ink, ctx: ctx)
            draw(row.unit, x: 330, y: y, size: 12, medium: false, color: muted, ctx: ctx)
            draw(row.reference, x: 430, y: y, size: 12, medium: false, color: muted, ctx: ctx)
            y -= 22
        }
        y -= 8
        draw(spec.notes, x: 40, y: y, size: 11, medium: false, color: muted, ctx: ctx)
        draw("本页由体检档案在本机生成，只用于界面演示。不是医疗机构出具的报告。", x: 40, y: 36, size: 9, medium: false, color: muted, ctx: ctx)
        _ = body
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    private static func draw(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat, medium: Bool, color: CGColor, ctx: CGContext) {
        guard !string.isEmpty else { return }
        let fontName = medium ? "PingFangSC-Medium" : "PingFangSC-Regular"
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, ctx)
    }

    private static var specs: [SampleSpec] {
        let hospital = "临江市第一人民医院体检中心"
        let clinic = "青禾健康体检中心"
        return [
            spec(
                id: "A1000000-0000-4000-8000-000000000001",
                title: "血液检查 2025年3月18日",
                y: 2025, m: 3, d: 18,
                type: .blood,
                facility: hospital,
                notes: "演示：年度体检血常规，各项在所填参考范围内。",
                rows: [
                    row("白细胞计数", "5.6", "×10^9/L", "3.5-9.5"),
                    row("红细胞计数", "4.8", "×10^12/L", "4.3-5.8"),
                    row("血红蛋白", "148", "g/L", "130-175"),
                    row("血小板计数", "186", "×10^9/L", "125-350"),
                    row("中性粒细胞百分数", "58", "%", "40-75"),
                    row("淋巴细胞百分数", "32", "%", "20-50")
                ]
            ),
            spec(
                id: "A1000000-0000-4000-8000-000000000002",
                title: "血液检查 2025年8月2日",
                y: 2025, m: 8, d: 2,
                type: .blood,
                facility: hospital,
                notes: "演示：虚构的发热后复查，白细胞升高，血红蛋白低于下限。",
                rows: [
                    row("白细胞计数", "11.2", "×10^9/L", "3.5-9.5"),
                    row("红细胞计数", "4.2", "×10^12/L", "4.3-5.8"),
                    row("血红蛋白", "121", "g/L", "130-175"),
                    row("血小板计数", "108", "×10^9/L", "125-350"),
                    row("中性粒细胞百分数", "82", "%", "40-75"),
                    row("淋巴细胞百分数", "12", "%", "20-50")
                ]
            ),
            spec(
                id: "A1000000-0000-4000-8000-000000000003",
                title: "血液检查 2026年1月15日",
                y: 2026, m: 1, d: 15,
                type: .blood,
                facility: hospital,
                notes: "演示：复查已回到所填参考范围内。",
                rows: [
                    row("白细胞计数", "6.4", "×10^9/L", "3.5-9.5"),
                    row("红细胞计数", "4.7", "×10^12/L", "4.3-5.8"),
                    row("血红蛋白", "139", "g/L", "130-175"),
                    row("血小板计数", "210", "×10^9/L", "125-350"),
                    row("中性粒细胞百分数", "61", "%", "40-75"),
                    row("淋巴细胞百分数", "28", "%", "20-50")
                ]
            ),
            spec(
                id: "A1000000-0000-4000-8000-000000000004",
                title: "生化检验 2025年3月18日",
                y: 2025, m: 3, d: 18,
                type: .biochemistry,
                facility: clinic,
                notes: "演示：总胆固醇和低密度脂蛋白高于上限。",
                rows: [
                    row("谷丙转氨酶", "22", "U/L", "7-40"),
                    row("空腹葡萄糖", "5.2", "mmol/L", "3.9-6.1"),
                    row("总胆固醇", "5.9", "mmol/L", "<5.2"),
                    row("低密度脂蛋白", "3.8", "mmol/L", "<3.4"),
                    row("尿酸", "360", "μmol/L", "208-428")
                ]
            ),
            spec(
                id: "A1000000-0000-4000-8000-000000000005",
                title: "生化检验 2026年1月15日",
                y: 2026, m: 1, d: 15,
                type: .biochemistry,
                facility: clinic,
                notes: "演示：血脂回到上限以内，转氨酶、血糖和尿酸偏高。虚构情节。",
                rows: [
                    row("谷丙转氨酶", "56", "U/L", "7-40"),
                    row("空腹葡萄糖", "6.8", "mmol/L", "3.9-6.1"),
                    row("总胆固醇", "4.8", "mmol/L", "<5.2"),
                    row("低密度脂蛋白", "3.0", "mmol/L", "<3.4"),
                    row("尿酸", "455", "μmol/L", "208-428")
                ]
            ),
            spec(
                id: "A1000000-0000-4000-8000-000000000006",
                title: "胸部 CT 2025年11月2日",
                y: 2025, m: 11, d: 2,
                type: .imaging,
                facility: hospital,
                notes: "演示结论：胸部 CT 平扫未见明确实性结节。这不是真实报告。",
                rows: [
                    row("心胸比", "0.47", "", "0.45-0.50")
                ]
            )
        ]
    }

    private static func spec(
        id: String,
        title: String,
        y: Int,
        m: Int,
        d: Int,
        type: ExamType,
        facility: String,
        notes: String,
        rows: [SampleMetricSpec]
    ) -> SampleSpec {
        SampleSpec(
            id: UUID(uuidString: id) ?? UUID(),
            title: title,
            date: Formatters.noon(y, m, d) ?? Date(),
            type: type,
            facility: facility,
            notes: notes,
            rows: rows
        )
    }

    private static func row(_ name: String, _ value: String, _ unit: String, _ reference: String) -> SampleMetricSpec {
        SampleMetricSpec(name: name, value: value, unit: unit, reference: reference)
    }
}
