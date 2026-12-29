import AppKit
import AVFoundation

struct Recording: Identifiable {
    let url: URL
    let date: Date
    let bytes: Int
    var id: URL { url }
}

@MainActor
final class Library: ObservableObject {
    @Published var items: [Recording] = []

    @Published private(set) var folder: URL = {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        let folder = UserDefaults.standard.string(forKey: "outputFolder")
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? movies.appendingPathComponent("JechRec")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = "Guardar aquí"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folder = url
        UserDefaults.standard.set(url.path, forKey: "outputFolder")
        reload()
    }

    func reload() {
        let keys: [URLResourceKey] = [.creationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? []
        items = urls
            .filter { ["mp4", "mov"].contains($0.pathExtension.lowercased()) }
            .map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                return Recording(url: url, date: values?.creationDate ?? .distantPast,
                                 bytes: values?.fileSize ?? 0)
            }
            .sorted { $0.date > $1.date }
    }

    func play(_ item: Recording) { NSWorkspace.shared.open(item.url) }
    func reveal(_ item: Recording) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
    func openFolder() { NSWorkspace.shared.open(folder) }

    func trash(_ item: Recording) {
        try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
        reload()
    }

    static func thumbnail(for url: URL) async -> NSImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 150)
        guard let image = try? await generator.image(at: .zero).image else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}
