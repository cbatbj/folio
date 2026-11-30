import Foundation

struct ParsedMetric: Identifiable, Equatable {
    var id = UUID()
    var included: Bool
    var name: String
    var valueText: String
    var unit: String
    var referenceText: String
}

struct ParseResult: Equatable {
    var metrics: [ParsedMetric]
    var suggestedDate: Date?
    var suggestedFacility: String?
    var suggestedType: ExamType
    var suggestedTitle: String
}

enum MetricParser {
    private static let headerWords: Set<String> = [
        "项目", "结果", "单位", "参考", "参考区间", "参考范围", "姓名", "性别", "年龄",
        "科室", "样本", "备注", "演示", "序号", "代号", "提示"
    ]

    static func parse(_ raw: String) -> ParseResult {
        let text = Numerals.normalize(raw)
        let lines = text.components(separatedBy: .newlines)
        var metrics: [ParsedMetric] = []
        var seen = Set<String>()

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { continue }
            guard let metric = metric(from: trimmed) else { continue }
            let key = AnalyteCatalog.canonical(metric.name)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            metrics.append(metric)
            if metrics.count >= 40 { break }
        }

        let date = suggestedDate(in: text)
        let facility = suggestedFacility(in: text)
        let kind = suggestedType(in: text, metrics: metrics)
        let title: String
        if let date {
            title = "\(kind.title) \(Formatters.day(date))"
        } else {
            title = kind.title
        }
        return ParseResult(
            metrics: metrics,
            suggestedDate: date,
            suggestedFacility: facility,
            suggestedType: kind,
            suggestedTitle: title
        )
    }

    private static func metric(from line: String) -> ParsedMetric? {
        if let analyte = AnalyteCatalog.match(in: line) {
            let reading = reading(from: line, fallbackUnit: analyte.unit, fallbackReference: analyte.referenceText)
            guard reading.valueText != nil else { return nil }
            return ParsedMetric(
                included: true,
                name: analyte.canonicalName,
                valueText: reading.valueText ?? "",
                unit: reading.unit,
                referenceText: reading.referenceText
            )
        }
        return weakMetric(from: line)
    }

    private static func weakMetric(from line: String) -> ParsedMetric? {
        guard line.range(of: #"\d"#, options: .regularExpression) != nil else { return nil }
        let masked = maskUnits(line)
        guard let valueRange = firstNumberRange(in: masked) else { return nil }
        let prefix = masked[..<valueRange.lowerBound]
        var name = String(prefix)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":：()（）[]【】*·.-")))
        if name.count < 2 || headerWords.contains(name) { return nil }
        if name.count > 24 { return nil }
        let reading = reading(from: line, fallbackUnit: "", fallbackReference: "")
        guard let valueText = reading.valueText else { return nil }
        return ParsedMetric(
            included: false,
            name: name,
            valueText: valueText,
            unit: reading.unit,
            referenceText: reading.referenceText
        )
    }

    private struct Reading {
        var valueText: String?
        var unit: String
        var referenceText: String
    }

    private static func reading(from line: String, fallbackUnit: String, fallbackReference: String) -> Reading {
        let masked = maskUnits(line)
        let rangeMatch = RegexBox.first(in: masked, pattern: #"(\d+(?:\.\d+)?)\s*[-~]\s*(\d+(?:\.\d+)?)"#)
        let upper = RegexBox.first(in: masked, pattern: #"(?:<=|≤|<)\s*(\d+(?:\.\d+)?)"#)
        let lower = RegexBox.first(in: masked, pattern: #"(?:>=|≥|>)\s*(\d+(?:\.\d+)?)"#)
        let referenceText: String
        var occupied: [Range<String.Index>] = []
        if let rangeMatch, let low = Double(rangeMatch[1]), let high = Double(rangeMatch[2]), low <= high {
            referenceText = "\(rangeMatch[1])-\(rangeMatch[2])"
            if let span = masked.range(of: rangeMatch[0]) { occupied.append(span) }
        } else if let upper {
            referenceText = "<\(upper[1])"
            if let span = masked.range(of: upper[0]) { occupied.append(span) }
        } else if let lower {
            referenceText = ">\(lower[1])"
            if let span = masked.range(of: lower[0]) { occupied.append(span) }
        } else if !fallbackReference.isEmpty {
            referenceText = fallbackReference
        } else {
            referenceText = ""
        }

        let valueText = firstNumber(in: masked, skipping: occupied)
        let unit = detectedUnit(in: line) ?? fallbackUnit
        return Reading(valueText: valueText, unit: unit, referenceText: referenceText)
    }

    private static func firstNumber(in text: String, skipping occupied: [Range<String.Index>]) -> String? {
        let ranges = RegexBox.ranges(in: text, pattern: #"[-+]?\d+(?:\.\d+)?"#)
        for range in ranges {
            let overlaps = occupied.contains { $0.overlaps(range) }
            if overlaps { continue }
            return String(text[range])
        }
        return nil
    }

    private static func firstNumberRange(in text: String) -> Range<String.Index>? {
        RegexBox.ranges(in: text, pattern: #"[-+]?\d+(?:\.\d+)?"#).first
    }

    static func maskUnits(_ line: String) -> String {
        var text = line
        let patterns = [
            #"×\s*10\s*\^\s*\d+\s*/\s*L"#,
            #"[xX*]\s*10\s*\^\s*\d+\s*/\s*L"#,
            #"10\s*\^\s*\d+\s*/\s*L"#,
            #"μmol/L"#,
            #"umol/L"#,
            #"µmol/L"#,
            #"mmol/L"#,
            #"nmol/L"#,
            #"mg/dL"#,
            #"g/L"#,
            #"U/L"#,
            #"mmHg"#
        ]
        for pattern in patterns {
            text = text.replacingOccurrences(of: pattern, with: " UNIT ", options: .regularExpression)
        }
        return text
    }

    private static func detectedUnit(in line: String) -> String? {
        let table: [(String, String)] = [
            ("×10^12/L", "×10^12/L"),
            ("×10^9/L", "×10^9/L"),
            ("x10^12/L", "×10^12/L"),
            ("x10^9/L", "×10^9/L"),
            ("10^12/L", "×10^12/L"),
            ("10^9/L", "×10^9/L"),
            ("μmol/L", "μmol/L"),
            ("umol/L", "μmol/L"),
            ("µmol/L", "μmol/L"),
            ("mmol/L", "mmol/L"),
            ("mg/dL", "mg/dL"),
            ("μg/L", "μg/L"),
            ("ug/L", "μg/L"),
            ("g/L", "g/L"),
            ("U/L", "U/L"),
            ("mmHg", "mmHg"),
            ("fL", "fL"),
            ("pg", "pg"),
            ("%", "%")
        ]
        let folded = line.lowercased()
        for (needle, display) in table {
            if folded.contains(needle.lowercased()) || line.contains(needle) {
                return display
            }
        }
        return nil
    }

    private static func suggestedDate(in text: String) -> Date? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d{4})\s*[年./\-]\s*(\d{1,2})\s*[月./\-]\s*(\d{1,2})"#) else {
            return nil
        }
        let full = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, options: [], range: full)
        let keywords = ["报告日期", "检验日期", "采样日期", "检查日期", "送检日期"]
        var best: (score: Int, date: Date)?
        for match in matches {
            guard let yearRange = Range(match.range(at: 1), in: text),
                  let monthRange = Range(match.range(at: 2), in: text),
                  let dayRange = Range(match.range(at: 3), in: text),
                  let year = Int(text[yearRange]),
                  let month = Int(text[monthRange]),
                  let day = Int(text[dayRange]),
                  let date = Formatters.noon(year, month, day) else { continue }
            let thisYear = Calendar.current.component(.year, from: Date())
            guard (1990...thisYear + 1).contains(year), (1...12).contains(month), (1...31).contains(day) else { continue }
            var score = 0
            if let span = Range(match.range, in: text) {
                let start = text.index(span.lowerBound, offsetBy: -12, limitedBy: text.startIndex) ?? text.startIndex
                let prefix = String(text[start..<span.lowerBound])
                if keywords.contains(where: { prefix.contains($0) }) {
                    score += 5
                }
            }
            if score > (best?.score ?? -1) {
                best = (score, date)
            }
        }
        return best?.date
    }

    private static func suggestedFacility(in text: String) -> String? {
        guard let found = RegexBox.first(in: text, pattern: #"([\u4e00-\u9fffA-Za-z0-9]{2,30}(?:医院|体检中心|卫生院|门诊部|诊所))"#) else {
            return nil
        }
        let name = found[1].trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    private static func suggestedType(in text: String, metrics: [ParsedMetric]) -> ExamType {
        let scores: [(ExamType, [String])] = [
            (.imaging, ["ct", "mri", "超声", "b超", "放射", "影像", "x线", "核磁", "钼靶", "平扫"]),
            (.urine, ["尿常规", "尿蛋白", "尿隐血", "尿液"]),
            (.biochemistry, ["生化", "转氨酶", "胆固醇", "甘油三酯", "肌酐", "尿酸", "葡萄糖", "糖化"]),
            (.blood, ["血常规", "白细胞", "红细胞", "血红蛋白", "血小板", "中性粒"]),
            (.checkup, ["总检", "综述", "健康体检", "体检报告"])
        ]
        let folded = text.lowercased()
        var bestKind = ExamType.other
        var bestScore = 0
        for (kind, words) in scores {
            let score = words.reduce(0) { partial, word in
                partial + (folded.contains(word) ? 1 : 0)
            }
            if score > bestScore {
                bestScore = score
                bestKind = kind
            }
        }
        if bestScore > 0 { return bestKind }
        let kinds = metrics.compactMap { metric -> ExamType? in
            AnalyteCatalog.all.first { $0.canonicalName == AnalyteCatalog.canonical(metric.name) }?.kind
        }
        guard !kinds.isEmpty else { return .other }
        return kinds.max { lhs, rhs in
            kinds.filter { $0 == lhs }.count < kinds.filter { $0 == rhs }.count
        } ?? .other
    }
}
