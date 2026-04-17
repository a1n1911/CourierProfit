import Foundation

@MainActor
final class FavoriteZonesStore {
    private let defaults: UserDefaults
    private let key = "favorite_delivery_zones"
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> [FavoriteZone] {
        guard let data = defaults.data(forKey: key) else { return [] }

        do {
            return try decoder.decode([FavoriteZone].self, from: data)
                .sorted { $0.createdAt > $1.createdAt }
        } catch {
            return []
        }
    }

    func save(_ zones: [FavoriteZone]) {
        guard let data = try? encoder.encode(zones) else { return }
        defaults.set(data, forKey: key)
    }
}
