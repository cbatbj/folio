import PDFKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct FilePreview: View {
    var data: Data
    var contentType: String
    var filename: String
    /// 嵌在外层滚动区域里时关掉 PDF 自己的滚轮，避免把周围内容压成一条。
    var interactive: Bool = true

    private var showsPDF: Bool {
        data.starts(with: Data("%PDF".utf8))
            || contentType == "com.adobe.pdf"
            || filename.lowercased().hasSuffix(".pdf")
    }

    var body: some View {
        Group {
            if data.isEmpty {
                missing
            } else if showsPDF {
                PDFKitRepresentable(data: data, interactive: interactive)
            } else if PlatformImage.image(from: data) != nil {
                ZoomableImage(data: data)
            } else {
                missing
            }
        }
        .frame(maxWidth: .infinity, maxHeight: interactive ? .infinity : nil)
        .background(Theme.paper)
    }

    private var missing: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.questionmark")
                .font(.largeTitle)
                .foregroundStyle(Theme.muted)
            Text("这份文件无法预览")
                .foregroundStyle(Theme.ink)
            Text("可以换一份 PDF 或照片，指标仍然可以手填。")
                .font(.callout)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

private struct ZoomableImage: View {
    var data: Data
    @State private var scale: CGFloat = 1
    @GestureState private var gestureScale: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            ScrollView([.horizontal, .vertical]) {
                if let image = PlatformImage.image(from: data) {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(width: max(proxy.size.width * scale * gestureScale, proxy.size.width))
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .gesture(
            MagnifyGesture()
                .updating($gestureScale) { value, state, _ in
                    state = value.magnification
                }
                .onEnded { value in
                    scale = min(max(scale * value.magnification, 1), 6)
                }
        )
        .accessibilityLabel("报告图片，可以双指放大")
    }
}

#if os(iOS)
private struct PDFKitRepresentable: UIViewRepresentable {
    var data: Data
    var interactive: Bool = true

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = UIColor(white: 0.94, alpha: 1)
        view.document = PDFDocument(data: data)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document == nil {
            uiView.document = PDFDocument(data: data)
        }
    }
}
#else
private struct PDFKitRepresentable: NSViewRepresentable {
    var data: Data
    var interactive: Bool

    func makeNSView(context: Context) -> PDFHostView {
        PDFHostView(data: data, interactive: interactive)
    }

    func updateNSView(_ nsView: PDFHostView, context: Context) {
        nsView.update(data: data)
    }
}

/// PDFView 的固有高度是整份文档，放进 SwiftUI 会把外层滚动挤没。宿主视图不报告这个高度。
private final class PDFHostView: NSView {
    let pdf = PDFView()
    private let interactive: Bool

    init(data: Data, interactive: Bool) {
        self.interactive = interactive
        super.init(frame: .zero)
        pdf.translatesAutoresizingMaskIntoConstraints = false
        pdf.autoScales = true
        pdf.displayMode = interactive ? .singlePageContinuous : .singlePage
        pdf.displayDirection = .vertical
        pdf.document = PDFDocument(data: data)
        addSubview(pdf)
        NSLayoutConstraint.activate([
            pdf.leadingAnchor.constraint(equalTo: leadingAnchor),
            pdf.trailingAnchor.constraint(equalTo: trailingAnchor),
            pdf.topAnchor.constraint(equalTo: topAnchor),
            pdf.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        interactive ? super.hitTest(point) : nil
    }

    func update(data: Data) {
        if pdf.document == nil {
            pdf.document = PDFDocument(data: data)
        }
    }
}
#endif
