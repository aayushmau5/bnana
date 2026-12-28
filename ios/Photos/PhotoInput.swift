import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private enum PhotoSource {
    case picker(PhotosPickerItem)
    case provider(NSItemProvider)
    case file(URL)

    func data() async throws -> Data {
        switch self {
        case .picker(let item):
            guard let data = try await item.loadTransferable(type: Data.self) else { throw PhotoError.unreadable }
            return data
        case .provider(let provider):
            guard
                let type = provider.registeredTypeIdentifiers.first(where: {
                    UTType($0)?.conforms(to: .image) == true
                })
            else { throw PhotoError.unreadable }
            return try await withCheckedThrowingContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
                    if let data {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(throwing: error ?? PhotoError.unreadable)
                    }
                }
            }
        case .file(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= PhotoEncoder.byteLimit else { throw PhotoError.tooLarge }
            return try Data(contentsOf: url, options: .mappedIfSafe)
        }
    }
}

@objc(BnanaPhotoInput)
public final class BnanaPhotoInput: NSObject {
    @objc public static func registerView() {
        MobNativeViewRegistry.shared.register("Bnana_Photos_Input") { props, send in
            guard let directory = props["directory"] as? String else { return AnyView(EmptyView()) }
            return AnyView(PhotoInput(directory: URL(fileURLWithPath: directory),
                                      disabled: props["disabled"] as? Bool ?? false, send: send))
        }
    }
}

// No account, network or gallery state here. Mob receives only staged file names.
private struct PhotoInput: View {
    let directory: URL
    let disabled: Bool
    let send: MobNativeSend
    @State private var items: [PhotosPickerItem] = []
    @State private var files = false
    @State private var preparing = false
    @State private var dropping = false
    @State private var task: Task<Void, Never>?

    private var sources: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $items, maxSelectionCount: 10, selectionBehavior: .ordered,
                         matching: .images, preferredItemEncoding: .current) {
                Label("Photos", systemImage: "photo.on.rectangle")
                    .frame(minWidth: 24, minHeight: 20)
            }
            .accessibilityLabel("Choose from Photos")
            Button { files = true } label: {
                Label("Files", systemImage: "folder")
                    .frame(minWidth: 24, minHeight: 20)
            }
            .accessibilityLabel("Choose from Files")
            PasteButton(supportedContentTypes: [.image]) { prepare($0.map(PhotoSource.provider)) }
        }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            sources.labelStyle(.titleAndIcon).fixedSize()
            sources.labelStyle(.iconOnly)
        }
        .font(.subheadline.weight(.medium))
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .tint(.blue)
        .disabled(disabled || preparing)
        .frame(maxWidth: .infinity, minHeight: 50)
        .padding(.horizontal, 12)
        .background {
            if dropping {
                Capsule().fill(.blue.opacity(0.18)).padding(.horizontal, 12)
            }
        }
        .background(GeometryReader { geometry in
            Color.clear.onChange(of: geometry.size.width, initial: true) { _, width in
                if width > 0 { send("width", ["points": Int(width)]) }
            }
        })
        .onChange(of: items) { _, value in
            if !value.isEmpty {
                prepare(value.map(PhotoSource.picker))
                items = []
            }
        }
        .fileImporter(isPresented: $files, allowedContentTypes: [.image],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): prepare(urls.map(PhotoSource.file))
            case .failure: send("failed", ["reason": "Couldn’t open these files."])
            }
        }
        .onDrop(of: [UTType.image], isTargeted: $dropping) { providers in
            guard !disabled, !preparing else { return false }
            prepare(providers.map(PhotoSource.provider))
            return true
        }
        .onDisappear { task?.cancel() }
    }

    private func prepare(_ sources: [PhotoSource]) {
        guard !disabled, !preparing, !sources.isEmpty else { return }
        guard sources.count <= 10 else {
            send("failed", ["reason": "Choose at most 10 photos."])
            return
        }
        preparing = true
        send("preparing", [:])
        task = Task {
            defer { preparing = false }
            var staged: [URL] = []
            do {
                for source in sources {
                    let data = try await source.data()
                    let jpeg = try await PhotoEncoder.jpeg(data)
                    try Task.checkCancellation()
                    let file = directory.appendingPathComponent(UUID().uuidString + ".jpg")
                    try jpeg.write(to: file, options: [.atomic, .completeFileProtection])
                    staged.append(file)
                }
                try Task.checkCancellation()
                send("ready", ["names": staged.map(\.lastPathComponent)])
            } catch {
                for file in staged { try? FileManager.default.removeItem(at: file) }
                send("failed", ["reason": (error as? PhotoError)?.localizedDescription
                                ?? "Couldn’t prepare the selection. Try again."])
            }
        }
    }
}
