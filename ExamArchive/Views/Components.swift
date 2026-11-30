import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct IntakeChrome: ViewModifier {
    @Binding var showFiles: Bool
    @Binding var showPhotos: Bool
    @Binding var photoItem: PhotosPickerItem?
    @Binding var showCamera: Bool
    var allowsMultiple: Bool
    var onFile: (LoadedFile) -> Void
    var onFailure: (String) -> Void

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $showFiles,
                allowedContentTypes: [.pdf, .image],
                allowsMultipleSelection: allowsMultiple
            ) { result in
                switch result {
                case .success(let urls):
                    for url in urls {
                        do {
                            onFile(try FileIntake.load(url: url))
                        } catch {
                            onFailure(error.localizedDescription)
                        }
                    }
                case .failure(let error):
                    onFailure(error.localizedDescription)
                }
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw IntakeError.unreadable
                        }
                        let type = FileIntake.sniff(data: data, filename: "photo.jpg")
                        let name = type == UTType.png.identifier ? "相册照片.png" : "相册照片.jpg"
                        let file = try FileIntake.validate(data: data, filename: name, contentType: type)
                        await MainActor.run { onFile(file) }
                    } catch {
                        await MainActor.run { onFailure(error.localizedDescription) }
                    }
                    await MainActor.run { photoItem = nil }
                }
            }
            .modifier(CameraSheet(isPresented: $showCamera, onFile: onFile, onFailure: onFailure))
    }
}

private struct CameraSheet: ViewModifier {
    @Binding var isPresented: Bool
    var onFile: (LoadedFile) -> Void
    var onFailure: (String) -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.sheet(isPresented: $isPresented) {
            CameraPicker { data in
                do {
                    let file = try FileIntake.validate(
                        data: data,
                        filename: "拍摄的报告.jpg",
                        contentType: UTType.jpeg.identifier
                    )
                    onFile(file)
                } catch {
                    onFailure(error.localizedDescription)
                }
            }
            .ignoresSafeArea()
        }
        #else
        content
        #endif
    }
}

struct ChineseDatePicker: View {
    var title: String
    @Binding var selection: Date
    @State private var showCalendar = false

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.muted)
            Button {
                showCalendar.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text(Formatters.day(selection))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "calendar")
                        .foregroundStyle(Theme.accent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.line)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title)，\(Formatters.day(selection))")
            .popover(isPresented: $showCalendar, arrowEdge: .bottom) {
                DatePicker(title, selection: $selection, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "zh-CN"))
                    .padding(12)
                    .frame(width: 320)
            }
        }
        #else
        DatePicker(title, selection: $selection, displayedComponents: .date)
            .environment(\.locale, Locale(identifier: "zh-CN"))
        #endif
    }
}

enum LibraryRoute: Hashable {
    case report(UUID)
    case trend(String)
}

extension View {
    func archiveDestinations() -> some View {
        navigationDestination(for: LibraryRoute.self) { route in
            switch route {
            case .report(let id):
                ReportDetailView(reportID: id)
            case .trend(let name):
                MetricTrendView(canonicalName: name)
            }
        }
    }
}

struct TypeChip: View {
    var type: ExamType

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: type.symbol)
            Text(type.title)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.accent.opacity(0.12), in: Capsule())
        .accessibilityLabel(type.title)
    }
}

struct StatusBadge: View {
    var status: RangeStatus

    var body: some View {
        Text(status.title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(foreground.opacity(0.12), in: Capsule())
            .accessibilityLabel(status.title)
    }

    private var foreground: Color {
        switch status {
        case .normal: Theme.good
        case .low, .high: Theme.danger
        case .unknown: Theme.muted
        }
    }
}

struct PlatformImage {
    static func image(from data: Data) -> Image? {
        #if os(iOS)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #else
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #endif
    }

    static func copy(_ string: String) {
        #if os(iOS)
        UIPasteboard.general.string = string
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }

    static func successHaptic() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
}
