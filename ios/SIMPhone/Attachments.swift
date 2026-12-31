import PhotosUI
import SIMCore
import SwiftUI
import UniformTypeIdentifiers

/// A photo or file waiting to go with the next message.
struct PendingAttachment: Identifiable, Equatable {
    let id = UUID()
    let file: Wire.Attachment
    /// A small preview for pictures.
    let thumbnail: UIImage?

    /// Pictures leave as JPEG no larger than this on their long side, which keeps a
    /// camera photo well under a megabyte and is plenty for the agent to read.
    static let maxSide: CGFloat = 2048

    init(file: Wire.Attachment, thumbnail: UIImage?) {
        self.file = file
        self.thumbnail = thumbnail
    }

    /// A picture as a downsized JPEG named `name`.jpg.
    init(image: UIImage, name: String) {
        let small = Self.downsized(image)
        self.init(file: Wire.Attachment(name: name + ".jpg", data: small.jpegData(compressionQuality: 0.8) ?? Data()),
                  thumbnail: small.preparingThumbnail(of: CGSize(width: 120, height: 120)))
    }

    /// A file as it is, except pictures the Mac can't show the agent (like HEIC),
    /// which become JPEG.
    init(data: Data, name: String) {
        let type = UTType(filenameExtension: (name as NSString).pathExtension)
        let shown: Set<UTType> = [.png, .jpeg, .gif, .webP]
        if let type, type.conforms(to: .image), !shown.contains(type), let image = UIImage(data: data) {
            self.init(image: image, name: (name as NSString).deletingPathExtension)
            return
        }
        self.init(file: Wire.Attachment(name: name, data: data),
                  thumbnail: type?.conforms(to: .image) == true
                      ? UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 120, height: 120)) : nil)
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }

    private static func downsized(_ image: UIImage) -> UIImage {
        let long = max(image.size.width, image.size.height)
        guard long > maxSide else { return image }
        let scale = maxSide / long
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// `picks` added to `current` while they fit under `Wire.Attachment.maxTotal`;
    /// `tooBig` when any were left out.
    static func adding(_ picks: [Self], to current: [Self]) -> (all: [Self], tooBig: Bool) {
        var all = current, tooBig = false
        var total = current.reduce(0) { $0 + $1.file.data.count }
        for p in picks {
            guard total + p.file.data.count <= Wire.Attachment.maxTotal else { tooBig = true; continue }
            total += p.file.data.count
            all.append(p)
        }
        return (all, tooBig)
    }

    static let tooBigNote = "That's too big. Photos and files can add up to \(Wire.Attachment.maxTotal >> 20) MB per message."

    /// Pasted pictures, named like photos.
    static func pasted(_ images: [UIImage]) -> [Self] {
        images.enumerated().map { n, i in Self(image: i, name: photoName(images.count > 1 ? n : 0)) }
    }

    /// "Photo 14.32.05", with a count when several are taken at once.
    static func photoName(_ n: Int = 0) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH.mm.ss"
        return "Photo " + f.string(from: Date()) + (n > 0 ? " \(n + 1)" : "")
    }
}

/// The paperclip in the composer: Photo Library, Take Photo, or Files.
struct AttachButton: View {
    let tint: Tint
    let add: ([PendingAttachment]) -> Void
    @State private var picking = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var shooting = false
    @State private var browsing = false

    var body: some View {
        Menu {
            Button("Photo Library", systemImage: "photo.on.rectangle") { picking = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo", systemImage: "camera") { shooting = true }
            }
            Button("Files", systemImage: "folder") { browsing = true }
        } label: {
            Group {
                if let i = IconCatalog.image("paperclip") {
                    Image(platformImage: i).resizable().interpolation(.high).scaledToFit().padding(.vertical, 4)
                } else {
                    Image(systemName: "paperclip").font(.system(size: 22, weight: .medium)).foregroundStyle(tint.color)
                }
            }
            .frame(width: 36, height: 42)
        }
        .accessibilityLabel("Attach")
        .photosPicker(isPresented: $picking, selection: $photos, maxSelectionCount: 10, matching: .images)
        .onChange(of: photos) {
            let items = photos
            photos = []
            Task {
                var found: [PendingAttachment] = []
                for (n, item) in items.enumerated() {
                    if let d = try? await item.loadTransferable(type: Data.self), let i = UIImage(data: d) {
                        found.append(PendingAttachment(image: i, name: PendingAttachment.photoName(items.count > 1 ? n : 0)))
                    }
                }
                add(found)
            }
        }
        .fullScreenCover(isPresented: $shooting) {
            CameraView { image in
                if let image { add([PendingAttachment(image: image, name: PendingAttachment.photoName())]) }
                shooting = false
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $browsing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            add(urls.compactMap { url in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let d = try? Data(contentsOf: url) else { return nil }
                return PendingAttachment(data: d, name: url.lastPathComponent)
            })
        }
    }
}

/// The system camera, for one photo. Calls `done` with nil when cancelled.
private struct CameraView: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

/// Previews of what's waiting to send, each with a remove button.
struct AttachmentChips: View {
    let items: [PendingAttachment]
    let remove: (PendingAttachment) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items) { item in
                    chip(item)
                        .overlay(alignment: .topTrailing) {
                            Button { remove(item) } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.6))
                                    .font(.system(size: 18))
                            }
                            .accessibilityLabel("Remove \(item.file.name)")
                            .offset(x: 6, y: -6)
                        }
                }
            }
            .padding(.top, 6)
            .padding(.trailing, 6)
        }
    }

    @ViewBuilder private func chip(_ item: PendingAttachment) -> some View {
        if let t = item.thumbnail {
            Image(uiImage: t)
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            Label(item.file.name, systemImage: "doc")
                .font(.caption)
                .lineLimit(1)
                .frame(maxWidth: 160)
                .padding(.horizontal, 10)
                .frame(height: 56)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}
