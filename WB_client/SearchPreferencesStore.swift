import Foundation

final class SearchPreferencesStore {
    struct State: Codable {
        var filters = TaskFilters()
        var autoAcceptSettings = SearchAutoAcceptSettings()
    }

    private let defaults: UserDefaults
    private let key = "search_preferences"
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> State {
        guard let data = defaults.data(forKey: key) else { return State() }

        do {
            return try decoder.decode(State.self, from: data)
        } catch {
            return State()
        }
    }

    func save(filters: TaskFilters, autoAcceptSettings: SearchAutoAcceptSettings) {
        let state = State(filters: filters, autoAcceptSettings: autoAcceptSettings)
        guard let data = try? encoder.encode(state) else { return }
        defaults.set(data, forKey: key)
    }
}
