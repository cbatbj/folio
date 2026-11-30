import Foundation

enum ExamType: String, CaseIterable, Identifiable, Codable, Hashable {
    case blood
    case biochemistry
    case imaging
    case urine
    case checkup
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blood: "血液检查"
        case .biochemistry: "生化检验"
        case .imaging: "影像检查"
        case .urine: "尿液检查"
        case .checkup: "综合体检"
        case .other: "其他"
        }
    }

    var symbol: String {
        switch self {
        case .blood: "drop.fill"
        case .biochemistry: "testtube.2"
        case .imaging: "lungs.fill"
        case .urine: "flask.fill"
        case .checkup: "list.clipboard.fill"
        case .other: "doc.text.fill"
        }
    }
}
