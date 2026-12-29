import Foundation

/// The apps of every Apple TV as it last reported them, so that the editor and the app buttons know
/// them while nothing is connected.
struct InstalledAppsCache {
    private struct Entry: Codable {
        var deviceID: String
        var apps: [RemoteApp]
    }

    let file: URL
    /// The Apple TV seen last comes last.
    private var entries: [Entry]

    init(file: URL) {
        self.file = file
        entries = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    func apps(for deviceID: String?) -> [RemoteApp] {
        if let deviceID { return entries.last { $0.deviceID == deviceID }?.apps ?? [] }
        return entries.last?.apps ?? []
    }

    /// An empty list means "not loaded yet", never "no apps": it doesn't replace what is known.
    mutating func store(_ apps: [RemoteApp], for deviceID: String) {
        guard !apps.isEmpty else { return }
        if let last = entries.last, last.deviceID == deviceID, last.apps == apps { return }
        entries.removeAll { $0.deviceID == deviceID }
        entries.append(Entry(deviceID: deviceID, apps: apps))
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }

    /// The name of an icon's file. Bundle IDs come from the Apple TV: nothing in one may lead out of the folder.
    static func iconFileName(for bundleID: String) -> String? {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_")
        guard !bundleID.isEmpty, bundleID.count <= 200, !bundleID.hasPrefix("."),
              bundleID.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return bundleID + ".icon"
    }
}

/// Whether an app button can open its app.
enum AppAvailability: Equatable {
    case available
    /// Not connected, or the list hasn't arrived yet.
    case unknown
    /// The connected Apple TV doesn't have the app any more.
    case missing

    static func of(_ bundleID: String, installed: [String], connected: Bool) -> AppAvailability {
        guard connected, !installed.isEmpty else { return .unknown }
        return installed.contains(bundleID) ? .available : .missing
    }
}
