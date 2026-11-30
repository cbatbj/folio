import Foundation

enum RangeStatus: String, Equatable {
    case normal
    case low
    case high
    case unknown

    var title: String {
        switch self {
        case .normal: "范围内"
        case .low: "偏低"
        case .high: "偏高"
        case .unknown: "未设参考"
        }
    }

    var isOutside: Bool {
        self == .low || self == .high
    }

    /// 上下限都按闭区间。只填了一侧时，另一侧不设限。没有数值或没有区间时不标超范围。
    static func evaluate(value: Double?, low: Double?, high: Double?) -> RangeStatus {
        guard let value else { return .unknown }
        if low == nil && high == nil { return .unknown }
        if let low, value < low { return .low }
        if let high, value > high { return .high }
        return .normal
    }
}

enum Numerals {
    static func normalize(_ raw: String) -> String {
        var scalars: [Character] = []
        scalars.reserveCapacity(raw.count)
        for character in raw {
            switch character {
            case "０": scalars.append("0")
            case "１": scalars.append("1")
            case "２": scalars.append("2")
            case "３": scalars.append("3")
            case "４": scalars.append("4")
            case "５": scalars.append("5")
            case "６": scalars.append("6")
            case "７": scalars.append("7")
            case "８": scalars.append("8")
            case "９": scalars.append("9")
            case "．", "。": scalars.append(".")
            case "－", "—", "–", "−": scalars.append("-")
            case "～", "〜", "~": scalars.append("~")
            case "＜": scalars.append("<")
            case "＞": scalars.append(">")
            case "↑", "↓", "⬆", "⬇", "▲", "▼":
                scalars.append(" ")
            default:
                scalars.append(character)
            }
        }
        return String(scalars)
    }
}

enum ValueParser {
    static func number(from raw: String) -> Double? {
        let text = Numerals.normalize(raw)
        guard let token = RegexBox.first(in: text, pattern: #"[-+]?\d+(?:\.\d+)?"#) else { return nil }
        return Double(token[0])
    }
}

struct ParsedRange: Equatable {
    var low: Double?
    var high: Double?
    var text: String
}

enum ReferenceParser {
    static func parse(_ raw: String) -> ParsedRange {
        let text = Numerals.normalize(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return ParsedRange(low: nil, high: nil, text: "")
        }
        if let pair = RegexBox.first(in: text, pattern: #"(\d+(?:\.\d+)?)\s*[-~]\s*(\d+(?:\.\d+)?)"#),
           let low = Double(pair[1]),
           let high = Double(pair[2]),
           low <= high {
            return ParsedRange(low: low, high: high, text: text)
        }
        if let upper = RegexBox.first(in: text, pattern: #"(?:<=|≤|<)\s*(\d+(?:\.\d+)?)"#),
           let high = Double(upper[1]) {
            return ParsedRange(low: nil, high: high, text: text)
        }
        if let lower = RegexBox.first(in: text, pattern: #"(?:>=|≥|>)\s*(\d+(?:\.\d+)?)"#),
           let low = Double(lower[1]) {
            return ParsedRange(low: low, high: nil, text: text)
        }
        return ParsedRange(low: nil, high: nil, text: text)
    }
}

enum RegexBox {
    static func first(in text: String, pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            let nsRange = match.range(at: index)
            guard nsRange.location != NSNotFound, let swiftRange = Range(nsRange, in: text) else { return "" }
            return String(text[swiftRange])
        }
    }

    static func ranges(in text: String, pattern: String) -> [Range<String.Index>] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let full = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, options: [], range: full).compactMap { match in
            Range(match.range, in: text)
        }
    }
}

enum MetricLine {
    static func format(name: String, value: String, unit: String, reference: String) -> String {
        [name, value, unit, reference]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "  ")
    }
}
