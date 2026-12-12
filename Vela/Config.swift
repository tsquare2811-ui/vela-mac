import Foundation

nonisolated enum Config {
    static let keyName = "vela.tmdbKey"

    static var tmdbKey: String {
        (UserDefaults.standard.string(forKey: keyName) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var hasTMDBKey: Bool { !tmdbKey.isEmpty }
}
