import Foundation

final class SettingsStore {
    static let shared = SettingsStore()

    private let key = "RealtimeSubtitleMac.settings.v1"
    private let defaults = UserDefaults.standard

    private init() {}

    func load() -> AppSettings {
        guard let data = defaults.data(forKey: key) else { return AppSettings() }
        do {
            return try JSONDecoder().decode(AppSettings.self, from: data)
        } catch {
            NSLog("Settings decode failed: \(error)")
            return AppSettings()
        }
    }

    func save(_ settings: AppSettings) {
        do {
            let data = try JSONEncoder().encode(settings)
            defaults.set(data, forKey: key)
        } catch {
            NSLog("Settings encode failed: \(error)")
        }
    }
}
