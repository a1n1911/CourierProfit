import Combine
import CoreLocation
import Foundation

@MainActor
final class AutoAcceptZoneViewModel: ObservableObject {
    @Published var activeOffices: [Office] = []
    @Published var candidateTasks: [CourierTask] = []
    @Published var bookingResults: [TaskBookingOutcome] = []
    @Published var favoriteZones: [FavoriteZone] = []
    @Published var favoriteZoneName = ""
    @Published var zone = DeliveryZone()
    @Published var settings = AutoAcceptSettings()
    @Published var statusMessage = "Поставьте минимум 3 точки и замкните контур зоны."
    @Published var isLoading = false
    @Published var isBooking = false
    @Published var acceptedOrdersCount = 0
    @Published var lastRefreshDate: Date?
    @Published private(set) var autoAcceptCycleCount = 0

    private let taskService: CourierTaskService
    private let favoriteZonesStore: FavoriteZonesStore
    private var autoAcceptTask: Task<Void, Never>?
    private var isScreenVisible = false
    private var isAppActive = false

    init(
        networkManager: NetworkManager,
        locationProvider: LocationProvider,
        favoriteZonesStore: FavoriteZonesStore
    ) {
        taskService = CourierTaskService(networkManager: networkManager, locationProvider: locationProvider)
        self.favoriteZonesStore = favoriteZonesStore
        favoriteZones = favoriteZonesStore.load()
    }

    convenience init(networkManager: NetworkManager) {
        self.init(
            networkManager: networkManager,
            locationProvider: LocationProvider(),
            favoriteZonesStore: FavoriteZonesStore()
        )
    }

    deinit {
        autoAcceptTask?.cancel()
    }

    func addZonePoint(_ coordinate: CLLocationCoordinate2D) {
        zone.addPoint(coordinate)
        updateStatusForZoneEditing()
    }

    func closeZone() {
        zone.close()
        updateStatusForZoneEditing()
        evaluateAutoAcceptLoop()
    }

    func clearZone() {
        zone.clear()
        favoriteZoneName = ""
        resetZoneDependentState()
        updateStatusForZoneEditing()
    }

    func saveCurrentZoneToFavorites() {
        guard zone.isValidPolygon else {
            statusMessage = "Сначала замкните зону, потом можно сохранить ее в избранное."
            return
        }

        let trimmedName = favoriteZoneName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            statusMessage = "Введите название зоны перед сохранением."
            return
        }

        if let index = favoriteZones.firstIndex(where: { $0.name.caseInsensitiveCompare(trimmedName) == .orderedSame }) {
            favoriteZones[index] = FavoriteZone(id: favoriteZones[index].id, name: trimmedName, zone: zone, createdAt: favoriteZones[index].createdAt)
            statusMessage = "Зона «\(trimmedName)» обновлена в избранном."
        } else {
            favoriteZones.insert(FavoriteZone(name: trimmedName, zone: zone), at: 0)
            statusMessage = "Зона «\(trimmedName)» сохранена в избранное."
        }

        persistFavoriteZones()
    }

    func applyFavoriteZone(_ favoriteZone: FavoriteZone) {
        resetZoneDependentState()
        zone = favoriteZone.zone
        favoriteZoneName = favoriteZone.name
        statusMessage = "Зона «\(favoriteZone.name)» загружена. Обновите кандидатов или запустите автопринятие."
    }

    func deleteFavoriteZones(at offsets: IndexSet) {
        for offset in offsets.sorted(by: >) {
            favoriteZones.remove(at: offset)
        }
        persistFavoriteZones()
    }

    func setScreenVisible(_ isVisible: Bool) {
        isScreenVisible = isVisible
        evaluateAutoAcceptLoop()
    }

    func setAppActive(_ isActive: Bool) {
        isAppActive = isActive
        evaluateAutoAcceptLoop()
    }

    func setAutoAcceptEnabled(_ isEnabled: Bool) {
        guard isEnabled else {
            settings.isEnabled = false
            statusMessage = "Автопринятие остановлено."
            stopAutoAcceptLoop()
            return
        }

        guard zone.isValidPolygon else {
            settings.isEnabled = false
            statusMessage = "Сначала замкните зону на карте."
            return
        }

        settings.isEnabled = true
        evaluateAutoAcceptLoop()
    }

    func toggleAutoAccept() {
        setAutoAcceptEnabled(!settings.isEnabled)
    }

    func refreshCandidates() async {
        await refreshState(shouldAutoAccept: false)
    }

    func acceptAllCandidates() async {
        guard !candidateTasks.isEmpty else {
            statusMessage = "Сначала обновите кандидатов: подходящих заказов пока нет."
            return
        }

        await book(tasks: candidateTasks, statusPrefix: "Ручное принятие")
    }

    private func evaluateAutoAcceptLoop() {
        let shouldRun = settings.isEnabled && zone.isValidPolygon && isScreenVisible && isAppActive
        if shouldRun {
            startAutoAcceptLoopIfNeeded()
        } else {
            stopAutoAcceptLoop()
        }
    }

    private func startAutoAcceptLoopIfNeeded() {
        guard autoAcceptTask == nil else { return }

        autoAcceptTask = Task { [weak self] in
            guard let self else { return }

            while !Task.isCancelled {
                await self.refreshState(shouldAutoAccept: true)

                if Task.isCancelled {
                    break
                }

                do {
                    let intervalSeconds = max(settings.pollingIntervalSeconds, 1)
                    try await Task.sleep(nanoseconds: UInt64(intervalSeconds * 1_000_000_000))
                } catch {
                    break
                }
            }
        }
    }

    private func stopAutoAcceptLoop() {
        autoAcceptTask?.cancel()
        autoAcceptTask = nil
    }

    private func persistFavoriteZones() {
        favoriteZonesStore.save(favoriteZones)
    }

    private func refreshState(shouldAutoAccept: Bool) async {
        guard zone.isValidPolygon else {
            updateStatusForZoneEditing()
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            acceptedOrdersCount = try await taskService.fetchAcceptedTaskCount()

            let filters = TaskFilters.autoAcceptDefaults(for: zone, settings: settings)
            let snapshot = try await taskService.loadTaskSnapshot(
                filters: filters,
                zone: zone,
                onProgress: { progress in
                    self.statusMessage = "Сканирую зону: \(progress.scannedOffices)/\(progress.totalOffices), найдено кандидатов: \(progress.foundTasks)"
                },
                onUpdate: { update in
                    self.activeOffices = update.activeOffices
                    self.candidateTasks = update.tasks
                }
            )

            activeOffices = snapshot.activeOffices
            candidateTasks = snapshot.tasks
            lastRefreshDate = Date()

            let remainingSlots = max(0, settings.targetOrdersCount - acceptedOrdersCount)

            guard shouldAutoAccept else {
                statusMessage = buildSnapshotStatus(remainingSlots: remainingSlots)
                return
            }

            autoAcceptCycleCount += 1

            if remainingSlots == 0 {
                statusMessage = "Лимит достигнут: уже принято \(acceptedOrdersCount) из \(settings.targetOrdersCount)."
                return
            }

            let tasksToAccept = Array(candidateTasks.prefix(remainingSlots))
            guard !tasksToAccept.isEmpty else {
                statusMessage = "В зоне \(activeOffices.count) ПВЗ, но подходящих заказов сейчас нет."
                return
            }

            await book(
                tasks: tasksToAccept,
                statusPrefix: "Автопринятие: цикл \(autoAcceptCycleCount)"
            )
        } catch {
            statusMessage = "Ошибка автопринятия: \(error.localizedDescription)"
        }
    }

    private func updateStatusForZoneEditing() {
        if zone.isValidPolygon {
            statusMessage = "Зона готова. Можно обновить список или включить автопринятие."
        } else if zone.points.isEmpty {
            statusMessage = "Поставьте минимум 3 точки и замкните контур зоны."
        } else {
            statusMessage = "Добавлено точек: \(zone.points.count). Нужно минимум 3 и замкнуть контур."
        }
    }

    private func buildSnapshotStatus(remainingSlots: Int) -> String {
        "В зоне \(activeOffices.count) ПВЗ, кандидатов \(candidateTasks.count), свободных слотов \(remainingSlots)."
    }

    private func book(tasks: [CourierTask], statusPrefix: String) async {
        isBooking = true
        let fallbackLocation = zone.centroid.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude)
        }
        let outcomes = await taskService.assignTasks(tasks, fallbackLocation: fallbackLocation)
        isBooking = false

        let successfulTaskIDs = Set(outcomes.filter(\.isSuccess).map(\.taskUID))
        bookingResults = Array((outcomes + bookingResults).prefix(30))
        candidateTasks.removeAll { successfulTaskIDs.contains($0.uid) }
        acceptedOrdersCount += successfulTaskIDs.count

        let bookedCount = successfulTaskIDs.count
        let errorCount = outcomes.count - bookedCount
        if bookedCount > 0 {
            OrderAcceptanceNotifier.playSuccessSound()
        }
        statusMessage = "\(statusPrefix): принято \(bookedCount), ошибок \(errorCount). Всего занято \(acceptedOrdersCount)/\(settings.targetOrdersCount)."
    }

    private func resetZoneDependentState() {
        settings.isEnabled = false
        activeOffices = []
        candidateTasks = []
        bookingResults = []
        acceptedOrdersCount = 0
        autoAcceptCycleCount = 0
        stopAutoAcceptLoop()
    }
}
