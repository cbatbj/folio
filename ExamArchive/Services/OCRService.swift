import Foundation
import Vision
import PDFKit
import CoreGraphics
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct OCROutcome: Sendable {
    var text: String
    var pageCount: Int
    var failure: String?
}

enum OCRService {
    /// 先读 PDF 文字层。扫描件没有文字层时，再用系统 Vision 在本机识别，最多 3 页。
    static func recognize(data: Data, contentType: String, filename: String) async -> OCROutcome {
        await Task.detached(priority: .userInitiated) {
            recognizeSync(data: data, contentType: contentType, filename: filename)
        }.value
    }

    private nonisolated static func recognizeSync(data: Data, contentType: String, filename: String) -> OCROutcome {
        if isPDF(data: data, contentType: contentType, filename: filename), let document = PDFDocument(data: data) {
            let embedded = embeddedText(document)
            if embedded.count >= 12 {
                return OCROutcome(text: String(embedded.prefix(100_000)), pageCount: document.pageCount, failure: nil)
            }
            return recognizePages(of: document)
        }
        guard let image = cgImage(from: data) else {
            return OCROutcome(text: "", pageCount: 0, failure: "这张图片无法打开，请换一张更清晰的照片，或直接手填指标。")
        }
        do {
            let text = try recognize(image: image)
            return OCROutcome(text: String(text.prefix(100_000)), pageCount: 1, failure: nil)
        } catch {
            return OCROutcome(text: "", pageCount: 1, failure: "系统文字识别没有完成，可以直接对照原件填写。")
        }
    }

    private nonisolated static func embeddedText(_ document: PDFDocument) -> String {
        let limit = min(document.pageCount, 3)
        var pages: [String] = []
        for index in 0..<limit {
            autoreleasepool {
                guard let page = document.page(at: index),
                      let string = page.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !string.isEmpty else { return }
                pages.append(string)
            }
        }
        return pages.joined(separator: "\n")
    }

    private nonisolated static func recognizePages(of document: PDFDocument) -> OCROutcome {
        let limit = min(document.pageCount, 3)
        var pages: [String] = []
        for index in 0..<limit {
            autoreleasepool {
                guard let page = document.page(at: index), let image = render(page) else { return }
                if let text = try? recognize(image: image), !text.isEmpty {
                    pages.append(text)
                }
            }
        }
        let joined = pages.joined(separator: "\n")
        if joined.isEmpty {
            return OCROutcome(text: "", pageCount: document.pageCount, failure: nil)
        }
        return OCROutcome(text: String(joined.prefix(100_000)), pageCount: document.pageCount, failure: nil)
    }

    private nonisolated static func render(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = 2
        let width = max(Int(bounds.width * scale), 1)
        let height = max(Int(bounds.height * scale), 1)
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: context)
        context.restoreGState()
        return context.makeImage()
    }

    private nonisolated static func cgImage(from data: Data) -> CGImage? {
        #if os(iOS)
        UIImage(data: data)?.cgImage
        #else
        guard let image = NSImage(data: data) else { return nil }
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #endif
    }

    private nonisolated static func recognize(image: CGImage) throws -> String {
        let attempts: [[String]] = [["zh-Hans", "zh-Hant", "en-US"], ["zh-Hans", "en-US"], []]
        var lastError: Error?
        for languages in attempts {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            if !languages.isEmpty {
                request.recognitionLanguages = languages
            }
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
                let lines = (request.results ?? [])
                    .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                    .compactMap { $0.topCandidates(1).first?.string }
                return lines.joined(separator: "\n")
            } catch {
                lastError = error
            }
        }
        throw lastError ?? CocoaError(.fileReadCorruptFile)
    }

    private nonisolated static func isPDF(data: Data, contentType: String, filename: String) -> Bool {
        if data.starts(with: Data("%PDF".utf8)) { return true }
        if contentType == "com.adobe.pdf" { return true }
        return filename.lowercased().hasSuffix(".pdf")
    }
}
