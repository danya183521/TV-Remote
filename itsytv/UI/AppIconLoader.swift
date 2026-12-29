import AppKit
import ItsytvCore

/// The icons of the Apple TV's apps: from memory, then from the cache on disk, then from the App Store.
@Observable
final class AppIconLoader {
    private(set) var icons: [String: NSImage] = [:]
    private var pending: Set<String> = []
    @ObservationIgnored private let folder: URL?
    /// The App Store may give an app a new icon: look again after a month.
    private static let lifetime: TimeInterval = 30 * 24 * 3600

    init(folder: URL? = AppIconLoader.cacheFolder) { self.folder = folder }

    private static var cacheFolder: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "TV Remote")
            .appendingPathComponent("AppIcons")
    }

    func loadIcons(for apps: [(bundleID: String, name: String)]) {
        for app in apps {
            guard icons[app.bundleID] == nil, !pending.contains(app.bundleID) else { continue }
            guard AppIconFetcher.appStoreID(for: app.bundleID) != nil else { continue }
            let cached = file(for: app.bundleID)
            if let cached, let image = NSImage(contentsOf: cached) {
                icons[app.bundleID] = image
                // An old icon is still shown while a new one is fetched, and stays if there is none.
                guard isOld(cached) else { continue }
            }
            pending.insert(app.bundleID)

            AppIconFetcher.fetchIconData(bundleID: app.bundleID, name: app.name) { [weak self] data in
                defer { self?.pending.remove(app.bundleID) }
                guard let data, let image = NSImage(data: data) else { return }
                self?.icons[app.bundleID] = image
                guard let cached else { return }
                try? FileManager.default.createDirectory(at: cached.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: cached, options: .atomic)
            }
        }
    }

    private func file(for bundleID: String) -> URL? {
        guard let folder, let name = InstalledAppsCache.iconFileName(for: bundleID) else { return nil }
        return folder.appendingPathComponent(name)
    }

    private func isOld(_ file: URL) -> Bool {
        guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return true }
        return Date().timeIntervalSince(date) > Self.lifetime
    }
}
