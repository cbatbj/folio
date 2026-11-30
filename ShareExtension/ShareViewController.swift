import UIKit
import UniformTypeIdentifiers

/// 分享扩展只把文件放进 App Group，不打开 SwiftData。主应用下次出现时再核对。
/// App Group 必须和主应用一致：group.app.examarchive.shared
class ShareViewController: UIViewController {
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let closeButton = UIButton(type: .system)
    private let appGroupID = "group.app.examarchive.shared"
    private let byteLimit = 80 * 1024 * 1024

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.953, green: 0.937, blue: 0.902, alpha: 1)
        preferredContentSize = CGSize(width: 360, height: 210)

        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.textColor = UIColor(red: 0.11, green: 0.14, blue: 0.19, alpha: 1)
        titleLabel.numberOfLines = 0
        titleLabel.text = "正在放入体检档案…"

        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.textColor = UIColor(red: 0.37, green: 0.42, blue: 0.47, alpha: 1)
        detailLabel.numberOfLines = 0
        detailLabel.text = "文件会留在你的设备上，打开应用后可以核对指标。"

        spinner.startAnimating()
        closeButton.setTitle("完成", for: .normal)
        closeButton.isHidden = true
        closeButton.addTarget(self, action: #selector(finish), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel, spinner, closeButton])
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { await receive() }
    }

    @objc private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    private func receive() async {
        guard let inbox = prepareInbox() else {
            await showFailure(
                title: "还不能收下这份文件",
                message: "请在 Xcode 里为主应用和分享扩展勾选同一个 App Group：\(appGroupID)，然后重新安装。"
            )
            return
        }
        let providers = (extensionContext?.inputItems as? [NSExtensionItem])?.flatMap { $0.attachments ?? [] } ?? []
        if providers.isEmpty {
            await showFailure(title: "没有找到文件", message: "请分享 PDF 或图片。")
            return
        }
        var saved = 0
        var lastError = "没有读到 PDF 或图片。"
        for provider in providers {
            do {
                if try await store(provider, in: inbox) {
                    saved += 1
                }
            } catch {
                lastError = error.localizedDescription
            }
        }
        if saved == 0 {
            await showFailure(title: "没能读取附件", message: lastError)
            return
        }
        await MainActor.run {
            self.extensionContext?.completeRequest(returningItems: nil)
        }
    }

    private func prepareInbox() -> URL? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            return nil
        }
        let inbox = base.appendingPathComponent("Inbox", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
            return inbox
        } catch {
            return nil
        }
    }

    private func store(_ provider: NSItemProvider, in inbox: URL) async throws -> Bool {
        let candidates = [UTType.pdf.identifier, UTType.image.identifier, UTType.jpeg.identifier, UTType.png.identifier, UTType.heic.identifier]
        guard let type = candidates.first(where: { provider.hasItemConformingToTypeIdentifier($0) }) else {
            return false
        }
        return try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? ShareInboxError.unreadable)
                    return
                }
                do {
                    let values = try url.resourceValues(forKeys: [.fileSizeKey])
                    if let size = values.fileSize, size > self.byteLimit {
                        continuation.resume(throwing: ShareInboxError.tooLarge)
                        return
                    }
                    let id = UUID().uuidString
                    let destination = inbox.appendingPathComponent(id + ".bin")
                    if FileManager.default.fileExists(atPath: destination.path) {
                        try FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.copyItem(at: url, to: destination)
                    let filename = provider.suggestedName ?? url.lastPathComponent
                    let meta: [String: String] = ["filename": filename, "contentType": type]
                    let metaURL = inbox.appendingPathComponent(id + ".json")
                    let data = try JSONSerialization.data(withJSONObject: meta)
                    try data.write(to: metaURL, options: .atomic)
                    continuation.resume(returning: true)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    @MainActor
    private func showFailure(title: String, message: String) {
        spinner.stopAnimating()
        spinner.isHidden = true
        titleLabel.text = title
        detailLabel.text = message
        closeButton.isHidden = false
    }
}

private enum ShareInboxError: LocalizedError {
    case unreadable
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .unreadable:
            "没有读到附件。请改用 PDF 或照片。"
        case .tooLarge:
            "文件超过 80MB，体检档案的私有库不适合放这么大的原件。"
        }
    }
}
