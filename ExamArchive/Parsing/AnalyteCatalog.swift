import Foundation

struct Analyte: Identifiable, Equatable {
    var canonicalName: String
    var aliases: [String]
    var unit: String
    var low: Double?
    var high: Double?
    var referenceText: String
    var kind: ExamType

    var id: String { canonicalName }
}

enum AnalyteCatalog {
    /// 通用成人参考，只用来填空和演示。真正判断以原报告上的区间为准。
    static let all: [Analyte] = [
        Analyte(canonicalName: "白细胞计数", aliases: ["白细胞计数", "白细胞", "WBC"], unit: "×10^9/L", low: 3.5, high: 9.5, referenceText: "3.5-9.5", kind: .blood),
        Analyte(canonicalName: "红细胞计数", aliases: ["红细胞计数", "红细胞", "RBC"], unit: "×10^12/L", low: 4.3, high: 5.8, referenceText: "4.3-5.8", kind: .blood),
        Analyte(canonicalName: "血红蛋白", aliases: ["血红蛋白", "HGB", "Hb"], unit: "g/L", low: 130, high: 175, referenceText: "130-175", kind: .blood),
        Analyte(canonicalName: "血小板计数", aliases: ["血小板计数", "血小板", "PLT"], unit: "×10^9/L", low: 125, high: 350, referenceText: "125-350", kind: .blood),
        Analyte(canonicalName: "中性粒细胞百分数", aliases: ["中性粒细胞百分数", "中性粒细胞百分比", "NEU%"], unit: "%", low: 40, high: 75, referenceText: "40-75", kind: .blood),
        Analyte(canonicalName: "淋巴细胞百分数", aliases: ["淋巴细胞百分数", "淋巴细胞百分比", "LYM%"], unit: "%", low: 20, high: 50, referenceText: "20-50", kind: .blood),
        Analyte(canonicalName: "谷丙转氨酶", aliases: ["谷丙转氨酶", "丙氨酸氨基转移酶", "ALT"], unit: "U/L", low: 7, high: 40, referenceText: "7-40", kind: .biochemistry),
        Analyte(canonicalName: "谷草转氨酶", aliases: ["谷草转氨酶", "天门冬氨酸氨基转移酶", "AST"], unit: "U/L", low: 13, high: 35, referenceText: "13-35", kind: .biochemistry),
        Analyte(canonicalName: "空腹葡萄糖", aliases: ["空腹葡萄糖", "空腹血糖", "葡萄糖", "血糖", "GLU"], unit: "mmol/L", low: 3.9, high: 6.1, referenceText: "3.9-6.1", kind: .biochemistry),
        Analyte(canonicalName: "糖化血红蛋白", aliases: ["糖化血红蛋白", "HbA1c"], unit: "%", low: 4.0, high: 6.0, referenceText: "4.0-6.0", kind: .biochemistry),
        Analyte(canonicalName: "总胆固醇", aliases: ["总胆固醇", "TC"], unit: "mmol/L", low: nil, high: 5.2, referenceText: "<5.2", kind: .biochemistry),
        Analyte(canonicalName: "甘油三酯", aliases: ["甘油三酯", "TG"], unit: "mmol/L", low: nil, high: 1.7, referenceText: "<1.7", kind: .biochemistry),
        Analyte(canonicalName: "低密度脂蛋白", aliases: ["低密度脂蛋白胆固醇", "低密度脂蛋白", "LDL-C", "LDL"], unit: "mmol/L", low: nil, high: 3.4, referenceText: "<3.4", kind: .biochemistry),
        Analyte(canonicalName: "高密度脂蛋白", aliases: ["高密度脂蛋白胆固醇", "高密度脂蛋白", "HDL-C", "HDL"], unit: "mmol/L", low: 1.0, high: nil, referenceText: ">1.0", kind: .biochemistry),
        Analyte(canonicalName: "肌酐", aliases: ["肌酐", "CREA", "Cr"], unit: "μmol/L", low: 57, high: 97, referenceText: "57-97", kind: .biochemistry),
        Analyte(canonicalName: "尿素", aliases: ["尿素氮", "尿素", "BUN"], unit: "mmol/L", low: 3.1, high: 8.0, referenceText: "3.1-8.0", kind: .biochemistry),
        Analyte(canonicalName: "尿酸", aliases: ["尿酸", "UA"], unit: "μmol/L", low: 208, high: 428, referenceText: "208-428", kind: .biochemistry),
        Analyte(canonicalName: "心胸比", aliases: ["心胸比", "CTR"], unit: "", low: 0.45, high: 0.50, referenceText: "0.45-0.50", kind: .imaging)
    ]

    static let commonUnits = ["g/L", "×10^9/L", "×10^12/L", "mmol/L", "μmol/L", "U/L", "%", "fL", "pg", "mmHg", "cm"]

    static func canonical(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        let folded = trimmed.lowercased()
        let stripped = folded
            .replacingOccurrences(of: #"\s*[(（][^)）]*[)）]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        for analyte in all {
            for alias in analyte.aliases {
                let foldedAlias = alias.lowercased()
                if folded == foldedAlias || stripped == foldedAlias {
                    return analyte.canonicalName
                }
            }
        }
        return trimmed
    }

    static func order(of name: String) -> Int {
        let key = canonical(name)
        return all.firstIndex { $0.canonicalName == key } ?? 10_000
    }

    static func match(in line: String) -> Analyte? {
        let folded = line.lowercased()
        var best: (analyte: Analyte, length: Int)?
        for analyte in all {
            let length = analyte.aliases
                .map { $0.lowercased() }
                .filter { containsAlias(folded, alias: $0) }
                .map(\.count)
                .max() ?? 0
            guard length > 0 else { continue }
            if length > (best?.length ?? 0) {
                best = (analyte, length)
            }
        }
        return best?.analyte
    }

    private static func containsAlias(_ line: String, alias: String) -> Bool {
        guard let range = line.range(of: alias) else { return false }
        let ascii = alias.unicodeScalars.allSatisfy { $0.isASCII }
        guard ascii else { return true }
        let beforeOK: Bool
        if range.lowerBound == line.startIndex {
            beforeOK = true
        } else {
            beforeOK = !isLatin(line[line.index(before: range.lowerBound)])
        }
        let afterOK: Bool
        if range.upperBound == line.endIndex {
            afterOK = true
        } else {
            afterOK = !isLatin(line[range.upperBound])
        }
        return beforeOK && afterOK
    }

    private static func isLatin(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        return CharacterSet.letters.contains(scalar) && scalar.isASCII
    }
}
